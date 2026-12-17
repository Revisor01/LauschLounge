import Foundation
import Observation
import LauschLoungeKit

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
    @ObservationIgnored private let session: ClosableSession
    @ObservationIgnored private let relay: DownloadRelay
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    /// Downloads under way, kept on disk, because the system may finish them while the app is not running.
    @ObservationIgnored private var pending: [String: PendingDownload] = [:]

    @ObservationIgnored private var partShares: [String: Double] = [:]
    /// Told whenever a download ends, so the queue can start the next.
    @ObservationIgnored var onSettled: ((String, DownloadOutcome) -> Void)?

    private func settle(_ uri: String, _ outcome: DownloadOutcome) {
        progress[uri] = nil
        onSettled?(uri, outcome)
    }

    /// Whether a download of the item is still known, also one carried over from before a restart.
    func isPending(_ item: MediaItem) -> Bool { pending.keys.contains { Self.owner(of: $0) == item.uri } }

    init() {
        let support = ActiveProfile.support
        var folder = support.appending(path: "\(DataFolder.name)/Downloads", directoryHint: .isDirectory)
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
        session = ClosableSession(URLSession(configuration: configuration, delegate: relay, delegateQueue: nil))
        relay.owner = self
        Task { await adoptRunningTasks() }
    }

    func record(for item: MediaItem) -> DownloadRecord? { index.record(for: item) }

    /// Lets go of the background session before another profile opens its own under the same name; its downloads start again with it.
    func shutDown() {
        relay.owner = nil
        session.close()
    }

    func isDownloading(_ item: MediaItem) -> Bool { progress[item.uri] != nil }

    func canDownload(_ item: MediaItem) -> Bool { item.downloadURL != nil }

    func fileURL(of record: DownloadRecord) -> URL { folder.appending(path: record.fileName) }

    /// With `waitForWiFi` the system holds the download until a network that costs nothing, such as WLAN.
    func download(_ item: MediaItem, podcast: MediaItem?, waitForWiFi: Bool = false) {
        guard let source = item.downloadURL else { return }
        var request = URLRequest(url: source)
        request.allowsExpensiveNetworkAccess = !waitForWiFi
        request.allowsConstrainedNetworkAccess = !waitForWiFi
        download(item, podcast: podcast, request: request, format: nil)
    }

    /// Starts a download from a prepared request, such as one signed for Audiobookshelf.
    func download(_ item: MediaItem, podcast: MediaItem?, request: URLRequest, format: String?, estimate: Int64? = nil) {
        guard record(for: item) == nil, tasks[item.uri] == nil, let source = request.url,
              let task = session.downloadTask(with: request) else { return }
        task.taskDescription = item.uri
        pending[item.uri] = PendingDownload(item: item, podcast: podcast, source: source, format: format, estimate: estimate)
        savePending()
        tasks[item.uri] = task
        progress[item.uri] = 0
        failures[item.uri] = nil
        task.resume()
    }

    /// Loads a book that comes in several files; it counts as downloaded once every file is there.
    func download(_ item: MediaItem, parts: [(request: URLRequest, format: String, start: Double)]) {
        guard !session.isClosed, record(for: item) == nil, !tasks.keys.contains(where: { Self.owner(of: $0) == item.uri }) else { return }
        guard parts.count > 1 else {
            if let only = parts.first { download(item, podcast: nil, request: only.request, format: only.format) }
            return
        }
        for (number, part) in parts.enumerated() {
            guard let source = part.request.url, let task = session.downloadTask(with: part.request) else { continue }
            let key = "\(item.uri)#\(number)"
            task.taskDescription = key
            pending[key] = PendingDownload(item: item, podcast: nil, source: source, format: part.format, part: number, start: part.start, total: parts.count)
            tasks[key] = task
            partShares[key] = 0
        }
        savePending()
        progress[item.uri] = 0
        failures[item.uri] = nil
        for key in tasks.keys where Self.owner(of: key) == item.uri { tasks[key]?.resume() }
    }

    /// The item a task key belongs to: a part key carries the file number after `#`.
    private static func owner(of key: String) -> String {
        guard let mark = key.lastIndex(of: "#"), Int(key[key.index(after: mark)...]) != nil else { return key }
        return String(key[..<mark])
    }

    /// Shows that preparing a download already went wrong, before any file was asked for.
    func fail(_ item: MediaItem, _ message: String) {
        failures[item.uri] = message
        settle(item.uri, .failed)
    }

    /// Shows a download as started while its address is still being looked up.
    func prepare(_ item: MediaItem) {
        failures[item.uri] = nil
        progress[item.uri] = 0
    }

    func cancel(_ item: MediaItem) {
        let uri = tasks.keys.first { Self.owner(of: $0) == item.uri }.map(Self.owner(of:))
            ?? pending.first { $0.value.item.isSame(as: item) }.map { Self.owner(of: $0.key) } ?? item.uri
        dropParts(of: uri)
        tasks.removeValue(forKey: uri)?.cancel()
        pending[uri] = nil
        savePending()
        settle(uri, .cancelled)
    }

    /// Stops every file of a book in several and removes the ones already loaded.
    private func dropParts(of uri: String) {
        for key in pending.keys where key != uri && Self.owner(of: key) == uri {
            tasks.removeValue(forKey: key)?.cancel()
            if let done = pending[key]?.done { try? FileManager.default.removeItem(at: folder.appending(path: done)) }
            pending[key] = nil
            partShares[key] = nil
        }
    }

    func remove(_ item: MediaItem) {
        cancel(item)
        guard let record = index.remove(item) else { return }
        for url in fileURLs(of: record) { try? FileManager.default.removeItem(at: url) }
        save()
    }

    func fileURLs(of record: DownloadRecord) -> [URL] { record.fileNames.map { folder.appending(path: $0) } }

    func removeAll() {
        for task in tasks.values { task.cancel() }
        tasks = [:]
        for uri in progress.keys { settle(uri, .cancelled) }
        let leftovers = PendingDownload.clear(&pending)
        savePending()
        for name in leftovers { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
        for record in index.records {
            for url in fileURLs(of: record) { try? FileManager.default.removeItem(at: url) }
        }
        partShares = [:]
        index = DownloadIndex()
        save()
    }

    var totalBytes: Int64 { index.totalBytes }

    private func save() {
        try? index.save(to: indexFile)
    }

    /// Wie oft das System alle Ereignisse eines Weckens übergeben hat.
    @ObservationIgnored private var eventRounds = 0

    /// Hält die App wach, bis die fertigen Downloads abgelegt sind; nach der Rückkehr friert das System sie wieder ein.
    func backgroundEventsHandled() async {
        let round = eventRounds
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while eventRounds == round || !relay.isIdle, !session.isClosed, ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    fileprivate func eventsFinished() {
        eventRounds += 1
    }

    private func savePending() {
        try? JSONEncoder().encode(pending).write(to: pendingFile, options: .atomic)
    }

    /// Picks up downloads that kept running while the app was closed.
    private func adoptRunningTasks() async {
        let running = await session.session.allTasks.compactMap { $0 as? URLSessionDownloadTask }
        for task in running {
            guard let uri = task.taskDescription, pending[uri] != nil else { task.cancel(); continue }
            tasks[uri] = task
            let expected = task.countOfBytesExpectedToReceive > 0 ? task.countOfBytesExpectedToReceive : pending[uri]?.estimate ?? 0
            progress[uri] = expected > 0 ? min(1, Double(task.countOfBytesReceived) / Double(expected)) : 0
        }
        // Entries whose task the system no longer knows will not finish anymore.
        let known = Set(running.compactMap(\.taskDescription))
        for uri in pending.keys where !known.contains(uri) && tasks[uri] == nil && pending[uri]?.done == nil {
            if pending[uri]?.part != nil {
                // One file of a book is lost, so the book cannot be completed.
                dropParts(of: Self.owner(of: uri))
            } else {
                pending[uri] = nil
            }
            onSettled?(Self.owner(of: uri), .failed)
        }
        savePending()
    }

    // MARK: Session events

    fileprivate func received(_ written: Int64, of expected: Int64, uri: String) {
        guard let entry = pending[uri] else { return }
        let size = expected > 0 ? expected : entry.estimate ?? 0
        guard size > 0 else { return }
        let share = min(1, Double(written) / Double(size))
        guard entry.part != nil, let total = entry.total else { progress[uri] = share; return }
        partShares[uri] = share
        let book = Self.owner(of: uri)
        let sum = partShares.filter { Self.owner(of: $0.key) == book }.values.reduce(0, +)
        progress[book] = min(1, sum / Double(total))
    }

    /// The temporary file is gone once the delegate returns, so it arrives here already moved.
    fileprivate func finished(uri: String?, file: URL?, status: Int, error: String?) {
        if let uri, let entry = pending[uri], entry.part != nil {
            return finishedPart(key: uri, entry: entry, file: file, status: status, error: error)
        }
        guard let uri, let entry = pending.removeValue(forKey: uri) else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        savePending()
        tasks[uri] = nil
        guard let file, error == nil, (200..<300).contains(status) else {
            if let file { try? FileManager.default.removeItem(at: file) }
            if error != DownloadRelay.cancelled {
                failures[uri] = error ?? String(localized: "The download failed (\(status)).")
            }
            return settle(uri, error == DownloadRelay.cancelled ? .cancelled : .failed)
        }
        let name = DownloadRecord.fileName(for: entry.item, source: entry.source, format: entry.format)
        let target = folder.appending(path: name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: file, to: target)
        } catch {
            failures[uri] = error.localizedDescription
            return settle(uri, .failed)
        }
        index.add(DownloadRecord(item: entry.item, podcast: entry.podcast, fileName: name, bytes: FolderSize.bytes(at: target), added: .now))
        save()
        settle(uri, .done)
    }

    /// One file of a book in several arrived; the book is recorded once the last one is there.
    private func finishedPart(key: String, entry: PendingDownload, file: URL?, status: Int, error: String?) {
        let book = Self.owner(of: key)
        tasks[key] = nil
        guard let file, error == nil, (200..<300).contains(status), let number = entry.part else {
            if let file { try? FileManager.default.removeItem(at: file) }
            dropParts(of: book)
            savePending()
            if error != DownloadRelay.cancelled {
                failures[book] = error ?? String(localized: "The download failed (\(status)).")
            }
            return settle(book, error == DownloadRelay.cancelled ? .cancelled : .failed)
        }
        let name = DownloadRecord.fileName(for: entry.item, source: entry.source, format: entry.format, part: number)
        let target = folder.appending(path: name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.moveItem(at: file, to: target)
        } catch {
            dropParts(of: book)
            savePending()
            failures[book] = error.localizedDescription
            return settle(book, .failed)
        }
        pending[key]?.done = name
        pending[key]?.bytes = FolderSize.bytes(at: target)
        partShares[key] = 1
        let siblings = pending.filter { Self.owner(of: $0.key) == book }.map(\.value)
        guard let total = entry.total, siblings.count == total, siblings.allSatisfy({ $0.done != nil }) else { return savePending() }
        let parts = siblings.sorted { ($0.part ?? 0) < ($1.part ?? 0) }
            .compactMap { sibling in sibling.done.map { DownloadRecord.Part(fileName: $0, start: sibling.start ?? 0) } }
        let bytes = siblings.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }
        for key in pending.keys where Self.owner(of: key) == book {
            pending[key] = nil
            partShares[key] = nil
        }
        savePending()
        index.add(DownloadRecord(item: entry.item, podcast: nil, fileName: parts[0].fileName, bytes: bytes, added: .now, parts: parts))
        save()
        settle(book, .done)
    }
}

/// URLSession calls its delegate off the main actor; this hands each event over.
private final class DownloadRelay: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let cancelled = "cancelled"
    weak var owner: DownloadManager?
    private let lock = NSLock()
    private var moved: [Int: URL] = [:]
    /// Abschlüsse, die noch auf dem Weg zum Besitzer sind.
    private var underway = 0

    var isIdle: Bool { lock.withLock { underway == 0 } }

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
        lock.withLock { underway += 1 }
        Task { @MainActor [weak owner] in
            owner?.finished(uri: uri, file: file, status: status, error: message)
            self.lock.withLock { self.underway -= 1 }
        }
    }

    /// The system woke the app for finished downloads; it waits for this call before suspending it again.
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor [weak owner] in owner?.eventsFinished() }
    }
}
