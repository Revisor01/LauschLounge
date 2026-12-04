import Foundation
import Observation
import LampionKit

/// Loads episodes onto the iPhone and keeps track of them; the files stay until the person removes them.
@MainActor
@Observable
final class DownloadManager {
    static let sessionIdentifier = "de.godsapp.lampion.downloads"

    private(set) var index: DownloadIndex
    /// Share loaded per item URI while a download runs.
    private(set) var progress: [String: Double] = [:]
    private(set) var failures: [String: String] = [:]

    /// Outside the caches folder, because the system empties that when space runs low.
    let folder: URL
    private var indexFile: URL { folder.appending(path: "index.json") }
    private var pendingFile: URL { folder.appending(path: "pending.json") }
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let relay: DownloadRelay
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Downloads under way, kept on disk, because the system may finish them while the app is not running.
    @ObservationIgnored private var pending: [String: PendingDownload] = [:]

    struct PendingDownload: Codable {
        let item: MediaItem
        let podcast: MediaItem?
        let source: URL
        /// The file format when the address does not show it.
        var format: String?
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var folder = support.appending(path: "Lampion/Downloads", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        self.folder = folder
        index = DownloadIndex.load(from: folder.appending(path: "index.json")).existing(in: folder)
        if let data = try? Data(contentsOf: folder.appending(path: "pending.json")),
           let stored = try? JSONDecoder().decode([String: PendingDownload].self, from: data) {
            pending = stored
        }
        let relay = DownloadRelay()
        self.relay = relay
        // A background session keeps loading while the iPhone is locked or the app is gone.
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        session = URLSession(configuration: configuration, delegate: relay, delegateQueue: nil)
        relay.owner = self
        Task { await adoptRunningTasks() }
    }

    func record(for item: MediaItem) -> DownloadRecord? { index.record(for: item) }

    func isDownloading(_ item: MediaItem) -> Bool { progress[item.uri] != nil }

    func canDownload(_ item: MediaItem) -> Bool { item.downloadURL != nil }

    func fileURL(of record: DownloadRecord) -> URL { folder.appending(path: record.fileName) }

    func download(_ item: MediaItem, podcast: MediaItem?) {
        guard let source = item.downloadURL else { return }
        download(item, podcast: podcast, request: URLRequest(url: source), format: nil)
    }

    /// Starts a download from a prepared request, such as one signed for Audiobookshelf.
    func download(_ item: MediaItem, podcast: MediaItem?, request: URLRequest, format: String?) {
        guard record(for: item) == nil, tasks[item.uri] == nil, let source = request.url else { return }
        let task = session.downloadTask(with: request)
        task.taskDescription = item.uri
        pending[item.uri] = PendingDownload(item: item, podcast: podcast, source: source, format: format)
        savePending()
        tasks[item.uri] = task
        progress[item.uri] = 0
        failures[item.uri] = nil
        task.resume()
    }

    /// Shows that preparing a download already went wrong, before any file was asked for.
    func fail(_ item: MediaItem, _ message: String) {
        progress[item.uri] = nil
        failures[item.uri] = message
    }

    /// Shows a download as started while its address is still being looked up.
    func prepare(_ item: MediaItem) {
        failures[item.uri] = nil
        progress[item.uri] = 0
    }

    func cancel(_ item: MediaItem) {
        let uri = tasks.keys.first { $0 == item.uri } ?? pending.first { $0.value.item.isSame(as: item) }?.key ?? item.uri
        tasks.removeValue(forKey: uri)?.cancel()
        pending[uri] = nil
        savePending()
        progress[uri] = nil
    }

    func remove(_ item: MediaItem) {
        cancel(item)
        guard let record = index.remove(item) else { return }
        try? FileManager.default.removeItem(at: fileURL(of: record))
        save()
    }

    func removeAll() {
        for task in tasks.values { task.cancel() }
        tasks = [:]
        progress = [:]
        pending = [:]
        savePending()
        for record in index.records { try? FileManager.default.removeItem(at: fileURL(of: record)) }
        index = DownloadIndex()
        save()
    }

    var totalBytes: Int64 { index.totalBytes }

    private func save() {
        try? index.save(to: indexFile)
    }

    private func savePending() {
        try? JSONEncoder().encode(pending).write(to: pendingFile, options: .atomic)
    }

    /// Picks up downloads that kept running while the app was closed.
    private func adoptRunningTasks() async {
        let running = await session.allTasks.compactMap { $0 as? URLSessionDownloadTask }
        for task in running {
            guard let uri = task.taskDescription, pending[uri] != nil else { task.cancel(); continue }
            tasks[uri] = task
            let expected = task.countOfBytesExpectedToReceive
            progress[uri] = expected > 0 ? Double(task.countOfBytesReceived) / Double(expected) : 0
        }
        // Entries whose task the system no longer knows will not finish anymore.
        let known = Set(running.compactMap(\.taskDescription))
        for uri in pending.keys where !known.contains(uri) && tasks[uri] == nil {
            pending[uri] = nil
        }
        savePending()
    }

    // MARK: Session events

    fileprivate func received(_ written: Int64, of expected: Int64, uri: String) {
        guard pending[uri] != nil, expected > 0 else { return }
        progress[uri] = min(1, Double(written) / Double(expected))
    }

    /// The temporary file is gone once the delegate returns, so it arrives here already moved.
    fileprivate func finished(uri: String?, file: URL?, status: Int, error: String?) {
        guard let uri, let entry = pending.removeValue(forKey: uri) else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        savePending()
        tasks[uri] = nil
        progress[uri] = nil
        guard let file, error == nil, (200..<300).contains(status) else {
            if let file { try? FileManager.default.removeItem(at: file) }
            if error != DownloadRelay.cancelled {
                failures[uri] = error ?? String(localized: "The download failed (\(status)).")
            }
            return
        }
        let name = DownloadRecord.fileName(for: entry.item, source: entry.source, format: entry.format)
        let target = folder.appending(path: name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: file, to: target)
        } catch {
            failures[uri] = error.localizedDescription
            return
        }
        index.add(DownloadRecord(item: entry.item, podcast: entry.podcast, fileName: name, bytes: FolderSize.bytes(at: target), added: .now))
        save()
    }
}

/// URLSession calls its delegate off the main actor; this hands each event over.
private final class DownloadRelay: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let cancelled = "cancelled"
    weak var owner: DownloadManager?
    private let lock = NSLock()
    private var moved: [Int: URL] = [:]

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let uri = downloadTask.taskDescription else { return }
        Task { @MainActor [weak owner] in owner?.received(totalBytesWritten, of: totalBytesExpectedToWrite, uri: uri) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let keep = FileManager.default.temporaryDirectory.appending(path: "lampion-\(UUID().uuidString)")
        if (try? FileManager.default.moveItem(at: location, to: keep)) != nil {
            lock.withLock { moved[downloadTask.taskIdentifier] = keep }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let file = lock.withLock { moved.removeValue(forKey: task.taskIdentifier) }
        let uri = task.taskDescription
        let response = task.response as? HTTPURLResponse
        let status = response?.statusCode ?? 0
        let mime = response?.mimeType?.lowercased() ?? ""
        // A web page in place of the file would otherwise be kept as a broken episode.
        let isAudio = mime.isEmpty || mime.hasPrefix("audio/") || mime.hasPrefix("video/") || mime.hasSuffix("octet-stream")
        let message: String? = switch error {
        case nil where !isAudio: String(localized: "The address does not lead to an audio file.")
        case nil: nil
        case let error as URLError where error.code == .cancelled: Self.cancelled
        case let error?: error.localizedDescription
        }
        Task { @MainActor [weak owner] in owner?.finished(uri: uri, file: file, status: status, error: message) }
    }

    /// The system woke the app for finished downloads; it waits for this call before suspending it again.
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {}
}
