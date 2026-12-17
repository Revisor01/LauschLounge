import Foundation

/// Where the app keeps its data on the device.
public enum DataFolder {
    /// The app's earlier name; a new one would hide downloads and caches from every update.
    public static let name = "Lampion"
}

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
        return DiskCache(directory: base.appending(path: DataFolder.name, directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory))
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

/// Books, series and positions of a media server's book libraries.
public struct BookShelf: Sendable, Equatable {
    public let books: [AudiobookshelfClient.Book]
    public let series: [AudiobookSeries]
    /// By book URI.
    public let progress: [String: BookProgress]
}

public struct BookProgress: Codable, Sendable, Equatable {
    public let seconds: Double
    public let finished: Bool
    public let lastPlayed: Date?
}

/// What one file of a book tells about where the listener is.
struct FileProgress {
    let duration: Double
    let position: Double
    let played: Bool
    let lastPlayed: Date?
}

extension BookProgress {
    /// Finished once every file is; otherwise the position in the file heard last.
    init(files: [FileProgress]) {
        let last = files.compactMap(\.lastPlayed).max()
        if !files.isEmpty, files.allSatisfy(\.played) {
            self.init(seconds: 0, finished: true, lastPlayed: last)
            return
        }
        var offset = 0.0
        var best: (date: Date, seconds: Double)?
        for file in files {
            if let date = file.lastPlayed, file.position > 0 || file.played, best.map({ date > $0.date }) ?? true {
                best = (date, file.played ? offset + file.duration : offset + file.position)
            }
            offset += file.duration
        }
        self.init(seconds: best?.seconds ?? 0, finished: false, lastPlayed: last)
    }
}

extension AudiobookshelfClient.Book {
    /// The file a position falls into, and the position within it.
    func file(at seconds: Double) -> (file: AudiobookshelfClient.AudioFile, seconds: Double)? {
        var offset = 0.0
        for (index, file) in audioFiles.enumerated() {
            let length = file.duration ?? 0
            if seconds < offset + length || index == audioFiles.count - 1 { return (file, max(0, seconds - offset)) }
            offset += length
        }
        return nil
    }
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
    /// The books of a series still to hear, in its order, for playing the series as a whole.
    public static func playRow(_ series: AudiobookSeries, states: [String: PlayState] = [:]) -> [MediaItem] {
        series.books.filter { !$0.listeningState(states[$0.uri]).isFinished }
    }

    /// How many books of a series are finished.
    public static func heard(_ series: AudiobookSeries, states: [String: PlayState] = [:]) -> Int {
        series.books.filter { $0.listeningState(states[$0.uri]).isFinished }.count
    }

    /// Choices for how long a series stays on "Continue Series" without being heard; zero keeps it.
    public static let keepChoices = [0, 4, 8, 16]

    /// Per series begun and not finished: its first book in progress, else the next one after the last finished;
    /// the series heard last first, and without one older than `keepWeeks` weeks unless that is zero.
    public static func continuing(
        _ series: [AudiobookSeries], states: [String: PlayState] = [:], hidden: Set<String> = [],
        lastHeard: [String: Date] = [:], keepWeeks: Int = 0, now: Date = Date()
    ) -> [MediaItem] {
        let cutoff = keepWeeks > 0 ? now.addingTimeInterval(-Double(keepWeeks) * 7 * 86_400) : nil
        let next = series.enumerated().compactMap { offset, series -> (offset: Int, heard: Date?, book: MediaItem)? in
            guard !hidden.contains(series.id) else { return nil }
            let listening = series.books.map { $0.listeningState(states[$0.uri]) }
            let index = listening.firstIndex(where: \.isInProgress) ?? listening.lastIndex(where: \.isFinished).flatMap { last in
                series.books.indices.first { $0 > last && !listening[$0].isFinished }
            }
            guard let index else { return nil }
            let heard = series.books.compactMap { lastHeard[$0.uri] }.max()
            // Ohne bekannte Zeit bleibt die Reihe: ob sie alt ist, lässt sich nicht sagen.
            if let cutoff, let heard, heard < cutoff { return nil }
            return (offset, heard, series.books[index])
        }
        return next.sorted { a, b in
            if a.heard != b.heard { return (a.heard ?? .distantPast) > (b.heard ?? .distantPast) }
            return a.offset < b.offset
        }.map(\.book)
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

    /// The newest unfinished episode of every podcast and every episode begun and not finished, however old, newest first.
    public static func current(latest: [MediaItem], all: [MediaItem], states: [String: PlayState] = [:]) -> [MediaItem] {
        let begun = all.filter { $0.listeningState(states[$0.uri]).isInProgress }
        var seen = Set<String>()
        return sortedNewestFirst((playlist(latest, states: states) + begun).filter { seen.insert($0.uri).inserted })
    }

    /// Keeps the newest episodes of one podcast.
    public static func trimmed(_ episodes: [MediaItem]) -> [MediaItem] {
        Array(sortedNewestFirst(episodes).prefix(keptPerPodcast))
    }

    /// Each date is read once; reading it inside the comparison took a minute for a few thousand episodes.
    public static func sortedNewestFirst(_ items: [MediaItem]) -> [MediaItem] {
        items.enumerated()
            .map { (offset: $0.offset, date: releaseDate($0.element), item: $0.element) }
            .sorted { a, b in
                if a.date != b.date { return (a.date ?? .distantPast) > (b.date ?? .distantPast) }
                return a.offset < b.offset
            }
            .map(\.item)
    }

    /// The release date of an episode; servers send it with or without fractions of a second.
    public static func releaseDate(_ item: MediaItem) -> Date? { item.released }
}

public extension Array where Element == [MediaItem] {
    /// One list after the other, each item once; the caller puts the source it ranks last at the end.
    var sequenced: [MediaItem] {
        var seen = Set<String>()
        return joined().filter { seen.insert($0.uri).inserted }
    }
}

// MARK: Stored lists

public enum StoredList {
    /// A stored list stays, rest included, while the server's first page still starts it the same way.
    public static func stillValid(_ stored: [MediaItem], firstPage: [MediaItem]) -> Bool {
        !stored.isEmpty && stored.count >= firstPage.count && zip(stored, firstPage).allSatisfy { $0.uri == $1.uri }
    }
}

public extension BookShelf {
    /// Several libraries as one shelf, books and series in name order.
    static func merged(_ shelves: [BookShelf]) -> BookShelf {
        BookShelf(
            books: shelves.flatMap(\.books).sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending },
            series: shelves.flatMap(\.series).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            progress: shelves.reduce(into: [:]) { all, shelf in all.merge(shelf.progress) { first, _ in first } }
        )
    }
}
