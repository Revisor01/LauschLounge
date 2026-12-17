import Foundation
import CryptoKit

public extension MediaItem {
    /// The audio file of a podcast episode at its publisher, when it can be fetched directly.
    /// Other providers put a web page there, such as Spotify's share link, so only episodes count.
    var downloadURL: URL? {
        guard mediaType == .podcastEpisode else { return nil }
        for mapping in providerMappings where mapping.available && !Self.streamOnlyProviders.contains(mapping.providerDomain) {
            guard let raw = mapping.url, let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http", url.host() != nil else { continue }
            return url
        }
        return nil
    }

    /// Providers whose address is a page or a protected stream, never a file.
    static let streamOnlyProviders: Set<String> = ["spotify", "tidal", "deezer", "qobuz", "ytmusic", "apple_music"]
}

/// Ein laufender Download; liegt auf der Platte, weil das System ihn beenden kann, während die App nicht läuft.
public struct PendingDownload: Codable, Sendable {
    public let item: MediaItem
    public let podcast: MediaItem?
    public let source: URL
    /// The file format when the address does not show it.
    public var format: String?
    /// For a book in several files: which file this is, where it begins, how many there are.
    public var part: Int?
    public var start: Double?
    public var total: Int?
    /// Set once this file is in place, while the others still load.
    public var done: String?
    public var bytes: Int64?
    /// Expected size when the server streams without telling it, as the transcoder does.
    public var estimate: Int64?

    public init(
        item: MediaItem, podcast: MediaItem?, source: URL, format: String? = nil,
        part: Int? = nil, start: Double? = nil, total: Int? = nil, estimate: Int64? = nil
    ) {
        self.item = item
        self.podcast = podcast
        self.source = source
        self.format = format
        self.part = part
        self.start = start
        self.total = total
        self.estimate = estimate
    }

    /// Leert die Liste und nennt die schon geladenen Dateien, die sonst liegen blieben.
    public static func clear(_ pending: inout [String: PendingDownload]) -> [String] {
        let files = pending.values.compactMap(\.done).sorted()
        pending = [:]
        return files
    }
}

/// An episode or audiobook kept on the device for listening without the server.
public struct DownloadRecord: Codable, Sendable, Hashable, Identifiable {
    public let item: MediaItem
    /// The show of an episode, or the album or playlist a track was loaded with, for its name and cover.
    public let podcast: MediaItem?
    /// Name of the file in the downloads folder.
    public let fileName: String
    public let bytes: Int64
    public let added: Date
    /// The files of a book that comes in several, in playing order; `fileName` is then the first of them.
    public let parts: [Part]?

    /// One file of a book in several, with where it begins within the whole book.
    public struct Part: Codable, Sendable, Hashable {
        public let fileName: String
        public let start: Double

        public init(fileName: String, start: Double) {
            self.fileName = fileName
            self.start = start
        }
    }

    public var id: String { item.uri }

    /// Every file that belongs to the item.
    public var fileNames: [String] { parts.map { $0.map(\.fileName) } ?? [fileName] }

    public init(item: MediaItem, podcast: MediaItem?, fileName: String, bytes: Int64, added: Date, parts: [Part]? = nil) {
        self.item = item
        self.podcast = podcast
        self.fileName = fileName
        self.bytes = bytes
        self.added = added
        self.parts = parts
    }

    /// Album order where the tracks know it, otherwise the order they were loaded in.
    public static func albumOrder(_ records: [DownloadRecord]) -> [DownloadRecord] {
        guard records.allSatisfy({ $0.item.trackNumber != nil }) else { return records.sorted { $0.added < $1.added } }
        return records.sorted { ($0.item.discNumber ?? 1, $0.item.trackNumber ?? 0) < ($1.item.discNumber ?? 1, $1.item.trackNumber ?? 0) }
    }

    /// A stable file name for an item, keeping the extension of the source so the player knows the format.
    /// `format` overrides the extension when the address carries none, as with Audiobookshelf's download route.
    /// `part` tells the files of a book in several apart.
    public static func fileName(for item: MediaItem, source: URL, format: String? = nil, part: Int? = nil) -> String {
        let key = part.map { "\(item.uri)#\($0)" } ?? item.uri
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let ext = format?.lowercased() ?? source.pathExtension.lowercased()
        let known = ["mp3", "m4a", "aac", "mp4", "m4b", "ogg", "opus", "wav", "flac"]
        return "\(digest).\(known.contains(ext) ? ext : "mp3")"
    }
}

/// The downloaded items, newest first, saved next to the files.
public struct DownloadIndex: Sendable, Equatable {
    public private(set) var records: [DownloadRecord]

    public init(records: [DownloadRecord] = []) {
        self.records = records.sorted { $0.added > $1.added }
    }

    /// The record of an item, also when the list shows the library's copy and the download came from the provider.
    public func record(for item: MediaItem) -> DownloadRecord? {
        records.first { $0.item.uri == item.uri } ?? records.first { $0.item.isSame(as: item) }
    }

    /// Adds a record, replacing an older one of the same item.
    public mutating func add(_ record: DownloadRecord) {
        records.removeAll { $0.item.uri == record.item.uri || $0.item.isSame(as: record.item) }
        records.insert(record, at: 0)
    }

    /// Removes the record of an item and returns it, so its file can go too.
    @discardableResult
    public mutating func remove(_ item: MediaItem) -> DownloadRecord? {
        guard let record = record(for: item) else { return nil }
        records.removeAll { $0.fileName == record.fileName }
        return record
    }

    public var totalBytes: Int64 { records.reduce(0) { $0 + $1.bytes } }

    public func records(of kind: MediaType) -> [DownloadRecord] { records.filter { $0.item.mediaType == kind } }

    public func bytes(of kind: MediaType) -> Int64 { records(of: kind).reduce(0) { $0 + $1.bytes } }

    /// Keeps only records whose file is still there, for when the system or a restore removed files.
    /// The records whose files are all there; a size recorded as zero is measured again.
    public func existing(in folder: URL) -> DownloadIndex {
        DownloadIndex(records: records.compactMap { record in
            guard record.fileNames.allSatisfy({ FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false)) }) else { return nil }
            guard record.bytes == 0 else { return record }
            let bytes = record.fileNames.reduce(Int64(0)) { $0 + FolderSize.bytes(at: folder.appending(path: $1)) }
            return DownloadRecord(item: record.item, podcast: record.podcast, fileName: record.fileName, bytes: bytes, added: record.added, parts: record.parts)
        })
    }

    public static func load(from file: URL) -> DownloadIndex {
        guard let data = try? Data(contentsOf: file),
              let records = try? JSONDecoder().decode([DownloadRecord].self, from: data) else { return DownloadIndex() }
        return DownloadIndex(records: records)
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: file, options: .atomic)
    }
}

/// Listening that happened without the server, waiting to be reported.
public struct ProgressReport: Codable, Sendable, Hashable {
    public let item: MediaItem
    public let seconds: Int
    public let finished: Bool
    public let at: Date

    public init(item: MediaItem, seconds: Int, finished: Bool, at: Date = .now) {
        self.item = item
        self.seconds = seconds
        self.finished = finished
        self.at = at
    }
}

/// Reports waiting for the server; only the latest of each item matters.
public struct ProgressOutbox: Sendable, Equatable {
    public private(set) var reports: [String: ProgressReport]

    public init(reports: [String: ProgressReport] = [:]) {
        self.reports = reports
    }

    public mutating func record(_ report: ProgressReport) {
        if let known = reports[report.item.uri], known.at > report.at { return }
        reports[report.item.uri] = report
    }

    /// Drops a report once the server has it, unless a newer one came in meanwhile.
    public mutating func delivered(_ report: ProgressReport) {
        if reports[report.item.uri] == report { reports[report.item.uri] = nil }
    }

    public var isEmpty: Bool { reports.isEmpty }

    /// Oldest first, so the server sees them in the order they happened.
    public var pending: [ProgressReport] { reports.values.sorted { $0.at < $1.at } }

    public static func load(from file: URL) -> ProgressOutbox {
        guard let data = try? Data(contentsOf: file),
              let reports = try? JSONDecoder().decode([String: ProgressReport].self, from: data) else { return ProgressOutbox() }
        return ProgressOutbox(reports: reports)
    }

    public func save(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(reports).write(to: file, options: .atomic)
    }
}
