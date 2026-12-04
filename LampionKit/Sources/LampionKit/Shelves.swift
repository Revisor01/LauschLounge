import Foundation

// MARK: Disk cache

/// Server lists kept on disk, so screens show the last known state before the server answers.
public struct DiskCache: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The cache of one server in the app's caches folder; the system may clear it when space runs low.
    public static func forServer(_ address: ServerAddress) -> DiskCache {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let name = address.baseURL.absoluteString.unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
        return DiskCache(directory: base.appending(path: "Lampion", directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory))
    }

    public func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: url(for: key)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url(for: key), options: .atomic)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Bytes the stored lists take up.
    public var size: Int64 { FolderSize.bytes(at: directory) }

    private func url(for key: String) -> URL {
        directory.appending(path: "\(key).json")
    }
}

/// How much a folder holds on disk.
public enum FolderSize {
    /// Bytes of all files below a folder; zero when it does not exist.
    public static func bytes(at folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}

// MARK: Browse

/// An entry of the server's browse tree: a folder with a path, or a playable item.
public struct BrowseEntry: Decodable, Sendable, Hashable {
    public let path: String?
    public let item: MediaItem

    enum CodingKeys: String, CodingKey { case path }

    public init(from decoder: Decoder) throws {
        path = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .path)
        item = try MediaItem(from: decoder)
    }

    /// The link back to the parent folder that every listing starts with.
    var isBackLink: Bool { item.name == ".." }
}

// MARK: Series

/// An audiobook series with its books in reading order.
public struct AudiobookSeries: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public var books: [MediaItem]

    public init(id: String, name: String, books: [MediaItem]) {
        self.id = id
        self.name = name
        self.books = books
    }

    /// The cover of the first book stands for the series.
    public var cover: MediaItem? { books.first }
}

public extension MAClient {
    func browse(path: String) async throws -> [BrowseEntry] {
        let value = try await sender.send("music/browse", ["path": .string(path)])
        guard case .array(let elements) = value else { throw MAError.unexpectedResponse }
        return elements.compactMap { try? $0.decode(BrowseEntry.self) }.filter { !$0.isBackLink }
    }

    /// Every series of the Audiobookshelf sources; the library lists carry no series, only the browse tree does.
    /// A series that does not answer keeps its `previous` state, so one slow folder no longer empties the shelf.
    func audiobookSeries(
        previous: [AudiobookSeries] = [], width: Int = 6,
        progress: (@Sendable (SyncProgress) async -> Void)? = nil
    ) async throws -> SeriesRefresh {
        let sources = try await providers().filter { $0.domain == "audiobookshelf" && $0.available }
        var folders: [BrowseEntry] = []
        for source in sources {
            for library in try await browse(path: "\(source.instanceId)://") {
                guard let path = library.path else { continue }
                folders += try await browse(path: path + "/s").filter { $0.path != nil }
            }
        }
        await progress?(SyncProgress(total: folders.count))
        let outcomes = await boundedMap(folders, width: width, progress: progress) { folder in
            try await browse(path: folder.path ?? "").map(\.item).filter { $0.mediaType == .audiobook }
        }
        var series: [AudiobookSeries] = []
        var failed = 0
        var firstError: Error?
        for (folder, outcome) in zip(folders, outcomes) {
            let id = folder.path ?? folder.item.uri
            switch outcome {
            case .success(let books):
                if !books.isEmpty { series.append(AudiobookSeries(id: id, name: folder.item.name, books: books)) }
            case .failure(let error):
                failed += 1
                firstError = firstError ?? error
                if let known = previous.first(where: { $0.id == id }) { series.append(known) }
            }
        }
        if let firstError, failed == folders.count, previous.isEmpty { throw firstError }
        return SeriesRefresh(series: series, failed: failed)
    }
}

/// The series after a refresh, and how many of them the server left unanswered.
public struct SeriesRefresh: Sendable, Equatable {
    public let series: [AudiobookSeries]
    public let failed: Int

    public var isComplete: Bool { failed == 0 }
}

public extension MediaItem {
    /// The title without the series part that Audiobookshelf appends after a bar.
    var bookTitle: String {
        guard let bar = name.range(of: " | ") else { return name }
        let title = name[..<bar.lowerBound].trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? name : title
    }
}

public enum SeriesShelf {
    /// The next book of each series where a book is finished and none is started.
    public static func continuing(_ series: [AudiobookSeries], states: [String: PlayState] = [:]) -> [MediaItem] {
        series.compactMap { series in
            let listening = series.books.map { $0.listeningState(states[$0.uri]) }
            guard !listening.contains(where: \.isInProgress),
                  let lastFinished = listening.lastIndex(where: \.isFinished) else { return nil }
            return series.books.indices
                .filter { $0 > lastFinished && !listening[$0].isFinished }
                .first
                .map { series.books[$0] }
        }
    }
}

// MARK: Mixing

public enum ShelfMix {
    /// One item from each list in turn, without repeating an item that several lists hold.
    public static func alternating(_ lists: [[MediaItem]], limit: Int) -> [MediaItem] {
        var result: [MediaItem] = []
        var seen = Set<String>()
        var index = 0
        while result.count < limit, lists.contains(where: { index < $0.count }) {
            for list in lists where index < list.count && result.count < limit {
                if seen.insert(list[index].uri).inserted { result.append(list[index]) }
            }
            index += 1
        }
        return result
    }
}

// MARK: Episodes

public enum EpisodeFeed {
    /// How many episodes per podcast the feed keeps.
    public static let keptPerPodcast = 100

    /// The newest episode of every podcast, newest first.
    public static func latest(_ episodes: [String: [MediaItem]]) -> [MediaItem] {
        sortedNewestFirst(episodes.values.compactMap { sortedNewestFirst($0).first })
    }

    /// All episodes of all podcasts, newest first.
    public static func all(_ episodes: [String: [MediaItem]]) -> [MediaItem] {
        sortedNewestFirst(episodes.values.flatMap { $0 })
    }

    /// The newest episodes not yet heard to the end, as a queue.
    public static func playlist(_ latest: [MediaItem], states: [String: PlayState] = [:]) -> [MediaItem] {
        latest.filter { !$0.listeningState(states[$0.uri]).isFinished }
    }

    /// Keeps the newest episodes of one podcast.
    public static func trimmed(_ episodes: [MediaItem]) -> [MediaItem] {
        Array(sortedNewestFirst(episodes).prefix(keptPerPodcast))
    }

    public static func sortedNewestFirst(_ items: [MediaItem]) -> [MediaItem] {
        items.enumerated().sorted { a, b in
            let da = releaseDate(a.element), db = releaseDate(b.element)
            if da != db { return (da ?? .distantPast) > (db ?? .distantPast) }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The release date of an episode; servers send it with or without fractions of a second.
    public static func releaseDate(_ item: MediaItem) -> Date? {
        guard let raw = item.details.releaseDate else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: raw) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let local = ISO8601DateFormatter()
        local.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        return local.date(from: raw)
    }
}
