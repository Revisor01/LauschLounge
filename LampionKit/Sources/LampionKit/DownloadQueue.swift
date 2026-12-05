import Foundation

/// How a download ended, as the queue needs to know it.
public enum DownloadOutcome: Sendable, Equatable {
    case done, failed, cancelled
}

/// One item waiting for its turn, with the album or playlist it came with.
public struct QueuedDownload: Codable, Sendable, Equatable {
    public let item: MediaItem
    public let collection: MediaItem?
    public var attempts: Int

    public init(item: MediaItem, collection: MediaItem?, attempts: Int = 0) {
        self.item = item
        self.collection = collection
        self.attempts = attempts
    }
}

/// Downloads in order across albums, a few at a time, because many at once make the server drop some.
public struct DownloadQueue: Codable, Sendable, Equatable {
    public static let parallel = 3
    /// A failed download goes to the back once more before it counts as failed.
    public static let attempts = 2

    public private(set) var waiting: [QueuedDownload] = []
    public private(set) var running: [QueuedDownload] = []

    public init() {}

    public func contains(_ uri: String) -> Bool {
        waiting.contains { $0.item.uri == uri } || running.contains { $0.item.uri == uri }
    }

    public var isEmpty: Bool { waiting.isEmpty && running.isEmpty }

    public mutating func add(_ item: MediaItem, collection: MediaItem?) {
        guard !contains(item.uri) else { return }
        waiting.append(QueuedDownload(item: item, collection: collection))
    }

    /// Moves as many as there are free places from waiting to running and returns them.
    public mutating func startable() -> [QueuedDownload] {
        var started: [QueuedDownload] = []
        while running.count < Self.parallel, !waiting.isEmpty {
            let next = waiting.removeFirst()
            running.append(next)
            started.append(next)
        }
        return started
    }

    /// Frees the place of a finished download; returns the item when it goes back for another try.
    @discardableResult
    public mutating func settled(_ uri: String, _ outcome: DownloadOutcome) -> MediaItem? {
        guard let index = running.firstIndex(where: { $0.item.uri == uri }) else {
            if outcome == .cancelled { waiting.removeAll { $0.item.uri == uri } }
            return nil
        }
        var job = running.remove(at: index)
        guard outcome == .failed, job.attempts + 1 < Self.attempts else { return nil }
        job.attempts += 1
        waiting.append(job)
        return job.item
    }

    /// After a restart nothing runs yet, so the ones that ran wait again in front.
    public mutating func restarted() {
        waiting = running + waiting
        running = []
    }

    public static func load(from data: Data?) -> DownloadQueue {
        guard let data, let queue = try? JSONDecoder().decode(DownloadQueue.self, from: data) else { return DownloadQueue() }
        return queue
    }
}

/// How much of an album or playlist lies on the iPhone.
public enum CollectionCoverage: Sendable, Equatable {
    case none, partial, complete

    /// Without a known track count, every downloaded track counts as the whole.
    public init(downloaded: Int, total: Int?) {
        if downloaded <= 0 { self = .none } else if let total, downloaded < total { self = .partial } else { self = .complete }
    }
}

public extension DownloadIndex {
    /// Downloaded tracks that came with a collection or belong to the album.
    func records(in collection: MediaItem) -> [DownloadRecord] {
        records.filter { $0.podcast?.uri == collection.uri || (collection.mediaType == .album && $0.item.album?.uri == collection.uri) }
    }
}
