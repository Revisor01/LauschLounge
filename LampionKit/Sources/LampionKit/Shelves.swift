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
    /// Bytes of a file, or of all files below a folder; zero when it does not exist.
    public static func bytes(at folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        if let values = try? folder.resourceValues(forKeys: keys), values.isRegularFile == true {
            return Int64(values.fileSize ?? 0)
        }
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
    public static func continuing(_ series: [AudiobookSeries], states: [String: PlayState] = [:], hidden: Set<String> = []) -> [MediaItem] {
        series.compactMap { series in
            guard !hidden.contains(series.id) else { return nil }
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

public extension Array where Element == [MediaItem] {
    /// One from each list in turn, each item once, so no source hides behind another.
    var interleaved: [MediaItem] {
        var result: [MediaItem] = []
        var seen = Set<String>()
        for index in 0..<(map(\.count).max() ?? 0) {
            for list in self where index < list.count && seen.insert(list[index].uri).inserted {
                result.append(list[index])
            }
        }
        return result
    }
}

// MARK: Stored lists

public enum StoredList {
    /// A stored list stays, rest included, while the server's first page still starts it the same way.
    public static func stillValid(_ stored: [MediaItem], firstPage: [MediaItem]) -> Bool {
        !stored.isEmpty && stored.count >= firstPage.count && zip(stored, firstPage).allSatisfy { $0.uri == $1.uri }
    }
}
