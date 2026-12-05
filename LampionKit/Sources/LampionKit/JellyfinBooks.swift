import Foundation

/// Audiobooks from Jellyfin's book libraries, in the shape the book shelf knows from Audiobookshelf.
public extension Jellyfin {
    /// Books, series and positions of every book library the user may see.
    struct BookShelf: Sendable, Equatable {
        public let books: [AudiobookshelfClient.Book]
        public let series: [AudiobookSeries]
        /// By book URI.
        public let progress: [String: BookProgress]
    }

    struct BookProgress: Codable, Sendable, Equatable {
        public let seconds: Double
        public let finished: Bool
        public let lastPlayed: Date?
    }

    /// Ids of the libraries Jellyfin keeps books in.
    internal static func bookLibraries(from data: Data) throws -> [String] {
        try JSONDecoder().decode(RawViews.self, from: data).Items.filter { $0.CollectionType == "books" }.map(\.Id)
    }

    internal static func bookEntries(from data: Data) throws -> (entries: [RawBookEntry], total: Int) {
        let raw = try JSONDecoder().decode(RawBookList.self, from: data)
        let entries = (raw.Items ?? []).compactMap(\.value)
        return (entries, raw.TotalRecordCount ?? entries.count)
    }

    /// Folder paths and names; only real folders can be a series, the library root is none.
    internal static func folders(from data: Data) throws -> [String: String] {
        let raw = try JSONDecoder().decode(RawBookList.self, from: data)
        var named: [String: String] = [:]
        for case let entry? in (raw.Items ?? []).map(\.value) {
            if let path = entry.Path, let name = entry.Name { named[path] = name }
        }
        return named
    }

    /// Files of one folder that share an album make one book; a folder of several books is their series.
    internal static func shelf(entries: [RawBookEntry], folders: [String: String]) -> BookShelf {
        let groups = Dictionary(grouping: entries) { BookKey(folder: directory($0.Path), album: $0.Album ?? $0.Id) }
        let perFolder = Dictionary(grouping: groups.keys, by: \.folder).mapValues(\.count)
        var books: [AudiobookshelfClient.Book] = []
        var progress: [String: BookProgress] = [:]
        var bySeries: [String: [(order: BookOrder, item: MediaItem)]] = [:]
        for (key, files) in groups {
            let sorted = files.sorted { BookOrder($0) < BookOrder($1) }
            let book = book(from: sorted, folderName: folders[key.folder])
            books.append(book)
            progress[book.item.uri] = self.progress(of: sorted)
            let seriesFolder = perFolder[key.folder] == 1 ? directory(key.folder) : key.folder
            if folders[seriesFolder] != nil { bySeries[seriesFolder, default: []].append((BookOrder(sorted[0]), book.item)) }
        }
        let series = bySeries.compactMap { folder, members -> AudiobookSeries? in
            guard members.count > 1, let name = folders[folder] else { return nil }
            return AudiobookSeries(id: "\(provider)-series-\(folder)", name: name, books: members.sorted { $0.order < $1.order }.map(\.item))
        }
        return BookShelf(
            books: books.sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending },
            series: series.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            progress: progress
        )
    }

    /// The same book with what the full entries add: narrators, chapters, file types and sizes.
    internal static func detailed(_ book: AudiobookshelfClient.Book, with entries: [RawBookEntry]) -> AudiobookshelfClient.Book {
        let byId = Dictionary(entries.map { ($0.Id, $0) }, uniquingKeysWith: { first, _ in first })
        let full = book.audioFiles.compactMap { byId[$0.ino] }
        guard full.count == book.audioFiles.count, let first = full.first else { return book }
        let narrators = first.people("Narrator").flatMap(splitNames)
        let artists = first.Artists ?? []
        let writers = artists.filter { !narrators.contains($0) }
        let authors = writers.isEmpty ? first.people("Author") : writers
        var offset = 0.0
        var chapters: [Chapter] = []
        for (file, entry) in zip(book.audioFiles, full) {
            let inner = entry.Chapters ?? []
            if full.count == 1, !inner.isEmpty {
                chapters = inner.enumerated().map { Chapter(position: $0.offset, name: $0.element.Name ?? "", start: Double($0.element.StartPositionTicks ?? 0) / ticksPerSecond, end: nil) }
            } else if full.count > 1 {
                chapters.append(Chapter(position: chapters.count, name: entry.Name ?? "", start: offset, end: offset + (file.duration ?? 0)))
            }
            offset += file.duration ?? 0
        }
        chapters = closed(chapters, total: offset)
        let files = zip(book.audioFiles, full).map { file, entry in
            let source = entry.MediaSources?.first?.value
            return AudiobookshelfClient.AudioFile(
                ino: file.ino, index: file.index, mimeType: nil, duration: file.duration,
                ext: (source?.Container ?? entry.Container ?? "").lowercased(), size: source?.Size ?? 0
            )
        }
        let item = book.item
        var details = item.details
        details.chapters = chapters
        details.bytes = files.reduce(0) { $0 + $1.size }
        let refined = MediaItem(
            itemId: item.itemId, provider: item.provider, name: item.name, uri: item.uri, mediaType: .audiobook,
            images: item.images, duration: item.duration, resumePositionMs: item.resumePositionMs, fullyPlayed: item.fullyPlayed,
            providerMappings: item.providerMappings,
            details: details, year: item.year, authors: authors.isEmpty ? item.authors : authors, narrators: narrators
        )
        return AudiobookshelfClient.Book(item: refined, libraryId: book.libraryId, audioFiles: files)
    }

    /// The file a position falls into, and the position within it.
    internal static func file(at seconds: Double, in book: AudiobookshelfClient.Book) -> (id: String, seconds: Double)? {
        var offset = 0.0
        for (index, file) in book.audioFiles.enumerated() {
            let length = file.duration ?? 0
            if seconds < offset + length || index == book.audioFiles.count - 1 { return (file.ino, max(0, seconds - offset)) }
            offset += length
        }
        return nil
    }

    // MARK: Building

    private struct BookKey: Hashable {
        let folder: String
        let album: String
    }

    private struct BookOrder: Comparable {
        let index: Int
        let name: String

        init(_ entry: RawBookEntry) {
            index = entry.IndexNumber ?? .max
            name = entry.SortName ?? entry.Name ?? ""
        }

        static func < (a: BookOrder, b: BookOrder) -> Bool {
            a.index != b.index ? a.index < b.index : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private static func directory(_ path: String?) -> String {
        guard let path, let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    private static func book(from files: [RawBookEntry], folderName: String?) -> AudiobookshelfClient.Book {
        let first = files[0]
        // A book in several files is known by its first file, so the id stays the same between loads.
        let id = first.Id
        let name = files.count > 1 ? (first.Album ?? folderName ?? first.Name ?? "") : (first.Name ?? "")
        let audio = files.enumerated().map { index, entry in
            AudiobookshelfClient.AudioFile(ino: entry.Id, index: index, mimeType: nil, duration: entry.RunTimeTicks.map { Double($0) / ticksPerSecond }, ext: "", size: 0)
        }
        let duration = audio.reduce(0) { $0 + ($1.duration ?? 0) }
        let state = progress(of: files)
        let details = ItemDetails(
            description: first.Overview.flatMap { $0.isEmpty ? nil : $0 }, genres: first.Genres ?? [],
            added: ISODate.parse(first.DateCreated), lastPlayed: state.lastPlayed
        )
        let item = MediaItem(
            itemId: id, provider: provider, name: name, uri: uri(.audiobook, id), mediaType: .audiobook,
            images: [image(first.ImageTags?["Primary"] != nil ? first.Id : nil)].compactMap { $0 },
            duration: duration > 0 ? duration : nil,
            resumePositionMs: state.finished ? nil : Int(state.seconds * 1000), fullyPlayed: state.finished,
            providerMappings: [ProviderMapping(itemId: id, providerDomain: provider, providerInstance: provider)],
            details: details, year: first.ProductionYear,
            authors: first.Artists?.first.map { [$0] } ?? []
        )
        return AudiobookshelfClient.Book(item: item, libraryId: nil, audioFiles: audio)
    }

    /// Finished once every file is; otherwise the position in the file heard last.
    private static func progress(of files: [RawBookEntry]) -> BookProgress {
        let last = files.compactMap { $0.UserData?.LastPlayedDate.flatMap(ISODate.parse) }.max()
        if files.allSatisfy({ $0.UserData?.Played == true }) { return BookProgress(seconds: 0, finished: true, lastPlayed: last) }
        var offset = 0.0
        var best: (date: Date, seconds: Double)?
        for entry in files {
            let length = entry.RunTimeTicks.map { Double($0) / ticksPerSecond } ?? 0
            if let data = entry.UserData, let date = ISODate.parse(data.LastPlayedDate) {
                let inside = Double(data.PlaybackPositionTicks ?? 0) / ticksPerSecond
                let position = data.Played == true ? offset + length : offset + inside
                if (inside > 0 || data.Played == true), best.map({ date > $0.date }) ?? true { best = (date, position) }
            }
            offset += length
        }
        return BookProgress(seconds: best?.seconds ?? 0, finished: false, lastPlayed: last)
    }

    private static func splitNames(_ joined: String) -> [String] {
        joined.components(separatedBy: CharacterSet(charactersIn: ",;")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Each chapter ends where the next begins, the last with the book.
    private static func closed(_ chapters: [Chapter], total: Double) -> [Chapter] {
        chapters.enumerated().map { index, chapter in
            Chapter(position: chapter.position, name: chapter.name, start: chapter.start, end: index + 1 < chapters.count ? chapters[index + 1].start : total)
        }
    }
}

public extension JellyfinClient {
    /// Every book of the user's book libraries; nil when the server has none.
    func bookShelf() async throws -> Jellyfin.BookShelf? {
        let libraries = try Jellyfin.bookLibraries(from: try await load("UserViews", [:]))
        guard !libraries.isEmpty else { return nil }
        var entries: [Jellyfin.RawBookEntry] = []
        var folders: [String: String] = [:]
        for library in libraries {
            folders.merge(try Jellyfin.folders(from: try await load("Items", [
                "ParentId": library, "Recursive": "true", "IncludeItemTypes": "Folder", "Fields": "Path",
            ]))) { a, _ in a }
            var start = 0
            while true {
                let page = try Jellyfin.bookEntries(from: try await load("Items", [
                    "ParentId": library, "Recursive": "true", "IncludeItemTypes": "AudioBook", "Fields": Jellyfin.bookFields,
                    "StartIndex": String(start), "Limit": String(Jellyfin.bookPage),
                ]))
                entries += page.entries
                start += page.entries.count
                if page.entries.isEmpty || start >= page.total { break }
            }
        }
        return Jellyfin.shelf(entries: entries, folders: folders)
    }

    /// The books with narrators, chapters and file sizes, fetched by their files.
    func detailed(_ books: [AudiobookshelfClient.Book]) async throws -> [AudiobookshelfClient.Book] {
        let ids = books.flatMap { $0.audioFiles.map(\.ino) }
        guard !ids.isEmpty else { return [] }
        let found = try Jellyfin.bookEntries(from: try await load("Items", ["Ids": ids.joined(separator: ","), "Fields": Jellyfin.bookDetailFields])).entries
        return books.map { Jellyfin.detailed($0, with: found) }
    }

    /// One file of a book as stored on the server.
    func bookFileURL(_ fileId: String) -> URL? {
        url("Audio/\(fileId)/stream", ["static": "true", "ApiKey": token])
    }

    /// Keeps the position on the file it falls into; a finished book marks all its files heard.
    func saveProgress(of book: AudiobookshelfClient.Book, seconds: Double, finished: Bool, at date: Date = .now) async throws {
        for request in progressRequests(book, seconds: seconds, finished: finished, at: date) { _ = try await send(request) }
    }

    /// Starts the book over, here and in Jellyfin's own players.
    func discardProgress(of book: AudiobookshelfClient.Book) async throws {
        for file in book.audioFiles {
            guard let request = userDataRequest(file.ino, ["PlaybackPositionTicks": 0, "Played": false]) else { continue }
            _ = try await send(request)
        }
    }

    internal func progressRequests(_ book: AudiobookshelfClient.Book, seconds: Double, finished: Bool, at date: Date) -> [URLRequest] {
        let stamp = ISO8601DateFormatter().string(from: date)
        if finished {
            return book.audioFiles.compactMap { userDataRequest($0.ino, ["PlaybackPositionTicks": 0, "Played": true, "LastPlayedDate": stamp]) }
        }
        guard let spot = Jellyfin.file(at: seconds, in: book) else { return [] }
        let ticks = Int64((spot.seconds * Jellyfin.ticksPerSecond).rounded())
        return [userDataRequest(spot.id, ["PlaybackPositionTicks": ticks, "Played": false, "LastPlayedDate": stamp])].compactMap { $0 }
    }

    private func userDataRequest(_ id: String, _ body: [String: any Sendable]) -> URLRequest? {
        guard var request = request("UserItems/\(id)/UserData", [:]),
              let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]) else { return nil }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data
        return request
    }
}

extension Jellyfin {
    static let bookFields = "ParentId,Path,SortName,ProductionYear,DateCreated,Genres,Overview"
    static let bookDetailFields = "People,Chapters,MediaSources"
    static let bookPage = 1000

    struct RawViews: Decodable {
        struct View: Decodable { let Id: String; let CollectionType: String? }
        let Items: [View]
    }

    struct RawBookList: Decodable {
        let Items: [Lossy<RawBookEntry>]?
        let TotalRecordCount: Int?
    }

    /// One file of a book library, or one of its folders.
    struct RawBookEntry: Decodable {
        struct Usage: Decodable { let PlaybackPositionTicks: Int64?; let Played: Bool?; let LastPlayedDate: String? }
        struct Person: Decodable { let Name: String?; let `Type`: String? }
        struct ChapterInfo: Decodable { let StartPositionTicks: Int64?; let Name: String? }
        struct Source: Decodable { let Container: String?; let Size: Int64? }

        let Id: String
        let Name: String?
        let Path: String?
        let SortName: String?
        let Album: String?
        let Artists: [String]?
        let IndexNumber: Int?
        let RunTimeTicks: Int64?
        let ProductionYear: Int?
        let DateCreated: String?
        let Genres: [String]?
        let Overview: String?
        let Container: String?
        let ImageTags: [String: String]?
        let UserData: Usage?
        let People: [Person]?
        let Chapters: [ChapterInfo]?
        let MediaSources: [Lossy<Source>]?

        func people(_ type: String) -> [String] {
            (People ?? []).filter { $0.Type == type }.compactMap(\.Name)
        }
    }
}
