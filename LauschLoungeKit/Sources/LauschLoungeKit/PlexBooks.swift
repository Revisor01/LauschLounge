import Foundation

/// Audiobooks from a Plex music library set aside for them: each album a book, its tracks the files.
public extension Plex {

    internal static func bookAlbums(from data: Data) throws -> [RawBookEntry] {
        (try JSONDecoder().decode(RawBookList.self, from: data).MediaContainer.Metadata ?? []).compactMap(\.value)
    }

    internal static func bookTracks(from data: Data) throws -> [RawBookEntry] {
        try bookAlbums(from: data)
    }

    internal static func bookTotal(from data: Data) throws -> Int? {
        try JSONDecoder().decode(RawBookList.self, from: data).MediaContainer.totalSize
    }

    /// Albums with their tracks become books; an author with several books becomes a series of them.
    internal static func bookShelf(albums: [RawBookEntry], tracks: [RawBookEntry]) -> BookShelf {
        let byAlbum = Dictionary(grouping: tracks) { $0.parentRatingKey ?? "" }
        var books: [AudiobookshelfClient.Book] = []
        var progress: [String: BookProgress] = [:]
        var byAuthor: [String: [(album: RawBookEntry, item: MediaItem)]] = [:]
        for album in albums {
            let files = (byAlbum[album.ratingKey] ?? []).sorted { ($0.parentIndex ?? 0, $0.index ?? .max) < ($1.parentIndex ?? 0, $1.index ?? .max) }
            guard !files.isEmpty else { continue }
            let state = self.progress(of: files)
            let book = book(album, files: files, state: state)
            books.append(book)
            progress[book.item.uri] = state
            if let author = album.parentRatingKey { byAuthor[author, default: []].append((album, book.item)) }
        }
        let series = byAuthor.compactMap { key, members -> AudiobookSeries? in
            guard members.count > 1 else { return nil }
            let ordered = members.sorted { ($0.album.year ?? .max, $0.item.name) < ($1.album.year ?? .max, $1.item.name) }
            return AudiobookSeries(id: "plex-series-\(key)", name: members[0].album.parentTitle ?? "", books: ordered.map(\.item))
        }
        return BookShelf(
            books: books.sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending },
            series: series.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending },
            progress: progress
        )
    }

    /// A book in one file with the chapters stored in the file; without any it keeps the one it has.
    internal static func withChapters(_ book: AudiobookshelfClient.Book, from data: Data) throws -> AudiobookshelfClient.Book {
        guard let entry = try bookAlbums(from: data).first, let marks = entry.Chapter, !marks.isEmpty else { return book }
        let total = book.item.duration ?? 0
        let chapters = marks.enumerated().map { index, mark in
            let end = index + 1 < marks.count ? Double(marks[index + 1].startTimeOffset ?? 0) / 1000 : (mark.endTimeOffset.map { Double($0) / 1000 } ?? total)
            return LauschLoungeKit.Chapter(position: index, name: mark.tag ?? "", start: Double(mark.startTimeOffset ?? 0) / 1000, end: end)
        }
        return replacing(book, chapters: chapters)
    }

    // MARK: Building

    private static func book(_ album: RawBookEntry, files: [RawBookEntry], state: BookProgress) -> AudiobookshelfClient.Book {
        var offset = 0.0
        var chapters: [LauschLoungeKit.Chapter] = []
        let audio = files.enumerated().map { index, track in
            let part = track.Media?.first?.Part?.first
            let length = Double(track.duration ?? 0) / 1000
            chapters.append(LauschLoungeKit.Chapter(position: index, name: track.title ?? "", start: offset, end: offset + length))
            offset += length
            let name = part?.file ?? part?.key ?? ""
            let ext = name.contains(".") ? String(name.split(separator: ".").last ?? "").lowercased() : (part?.container ?? "")
            return AudiobookshelfClient.AudioFile(ino: track.ratingKey, index: index, mimeType: nil, duration: length, ext: ext, size: part?.size ?? 0, url: part?.key)
        }
        let details = ItemDetails(
            description: album.summary.flatMap { $0.isEmpty ? nil : $0 }, genres: (album.Genre ?? []).compactMap(\.tag),
            chapters: chapters, bytes: audio.reduce(0) { $0 + $1.size },
            added: album.addedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }, lastPlayed: state.lastPlayed
        )
        let item = MediaItem(
            itemId: album.ratingKey, provider: "plex", name: album.title ?? "", uri: RawMetadata.uri(.audiobook, album.ratingKey), mediaType: .audiobook,
            images: [RawMetadata.image(album.thumb)].compactMap { $0 },
            duration: offset > 0 ? offset : nil,
            resumePositionMs: state.finished ? nil : Int((state.seconds * 1000).rounded()), fullyPlayed: state.finished,
            providerMappings: [ProviderMapping(itemId: album.ratingKey, providerDomain: "plex", providerInstance: "plex")],
            details: details, year: album.year,
            authors: album.parentTitle.map { [$0] } ?? []
        )
        return AudiobookshelfClient.Book(item: item, libraryId: nil, audioFiles: audio)
    }

    private static func replacing(_ book: AudiobookshelfClient.Book, chapters: [LauschLoungeKit.Chapter]) -> AudiobookshelfClient.Book {
        let item = book.item
        var details = item.details
        details.chapters = chapters
        let refined = MediaItem(
            itemId: item.itemId, provider: item.provider, name: item.name, uri: item.uri, mediaType: .audiobook,
            images: item.images, duration: item.duration, resumePositionMs: item.resumePositionMs, fullyPlayed: item.fullyPlayed,
            providerMappings: item.providerMappings,
            details: details, year: item.year, authors: item.authors, narrators: item.narrators
        )
        return AudiobookshelfClient.Book(item: refined, libraryId: book.libraryId, audioFiles: book.audioFiles)
    }

    private static func progress(of tracks: [RawBookEntry]) -> BookProgress {
        BookProgress(files: tracks.map { track in
            FileProgress(
                duration: Double(track.duration ?? 0) / 1000,
                position: Double(track.viewOffset ?? 0) / 1000,
                played: (track.viewCount ?? 0) > 0,
                lastPlayed: track.lastViewedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            )
        })
    }
}

public extension PlexMusicClient {
    /// Every book of the library: its albums, then all its tracks in pages.
    func bookShelf(section: String) async throws -> BookShelf {
        let albums = try await all(section: section, type: 9)
        let tracks = try await all(section: section, type: 10)
        return Plex.bookShelf(albums: albums, tracks: tracks)
    }

    /// The chapters stored in a book of one file; other books have one chapter per track already.
    func withChapters(_ book: AudiobookshelfClient.Book) async throws -> AudiobookshelfClient.Book {
        guard book.audioFiles.count == 1, let track = book.audioFiles.first else { return book }
        return try Plex.withChapters(book, from: try await load("/library/metadata/\(track.ino)", ["includeChapters": "1"]))
    }

    /// One file of a book as stored on the server.
    func bookFileURL(_ file: AudiobookshelfClient.AudioFile) -> URL? {
        guard let key = file.url, key.hasPrefix("/") else { return nil }
        var parts = URLComponents(url: base.appending(path: key), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "X-Plex-Token", value: token)]
        return parts?.url
    }

    /// Keeps the position on the track it falls into; a finished book marks all its tracks heard.
    func saveProgress(of book: AudiobookshelfClient.Book, seconds: Double, finished: Bool) async throws {
        for request in progressRequests(book, seconds: seconds, finished: finished) { _ = try await send(request) }
    }

    /// Starts the book over, here and in Plex's own players.
    func discardProgress(of book: AudiobookshelfClient.Book) async throws {
        for request in discardRequests(book) { _ = try await send(request) }
    }

    internal func progressRequests(_ book: AudiobookshelfClient.Book, seconds: Double, finished: Bool) -> [URLRequest] {
        if finished { return book.audioFiles.compactMap { request("/:/scrobble", ["key": $0.ino, "identifier": Plex.libraryIdentifier]) } }
        // Without the shadowing name and the inferred tuple, the compiler of Xcode 26 crashes here.
        let spot: (file: AudiobookshelfClient.AudioFile, seconds: Double)? = book.file(at: seconds)
        guard let spot else { return [] }
        let fields = ["key": spot.file.ino, "identifier": Plex.libraryIdentifier, "time": String(Int((spot.seconds * 1000).rounded())), "state": "stopped"]
        guard var progress = self.request("/:/progress", fields) else { return [] }
        progress.httpMethod = "PUT"
        return [progress]
    }

    internal func discardRequests(_ book: AudiobookshelfClient.Book) -> [URLRequest] {
        book.audioFiles.compactMap { request("/:/unscrobble", ["key": $0.ino, "identifier": Plex.libraryIdentifier]) }
    }

    private func all(section: String, type: Int) async throws -> [Plex.RawBookEntry] {
        var entries: [Plex.RawBookEntry] = []
        var start = 0
        while true {
            let data = try await load("/library/sections/\(section)/all", ["type": String(type)], start: start, size: Plex.bookPage)
            let page = try Plex.bookAlbums(from: data)
            entries += page
            start += Plex.bookPage
            let total = try Plex.bookTotal(from: data) ?? 0
            if page.isEmpty || start >= total { break }
        }
        return entries
    }
}

extension Plex {
    static let libraryIdentifier = "com.plexapp.plugins.library"
    static let bookPage = 2000

    struct RawBookList: Decodable {
        struct Container: Decodable {
            let totalSize: Int?
            let Metadata: [Lossy<RawBookEntry>]?
        }
        let MediaContainer: Container
    }

    /// An album or a track of a book library, with what a book needs of it.
    struct RawBookEntry: Decodable {
        struct Tag: Decodable { let tag: String? }
        struct MediaInfo: Decodable { let Part: [PartInfo]? }
        struct PartInfo: Decodable { let key: String?; let file: String?; let size: Int64?; let container: String? }
        struct Mark: Decodable { let tag: String?; let startTimeOffset: Int?; let endTimeOffset: Int? }

        let ratingKey: String
        let parentRatingKey: String?
        let title: String?
        let parentTitle: String?
        let summary: String?
        let thumb: String?
        let year: Int?
        let addedAt: Int?
        let index: Int?
        let parentIndex: Int?
        let duration: Int?
        let viewOffset: Int?
        let viewCount: Int?
        let lastViewedAt: Int?
        let Genre: [Tag]?
        let Media: [MediaInfo]?
        let Chapter: [Mark]?

        enum CodingKeys: String, CodingKey {
            case ratingKey, parentRatingKey, title, parentTitle, summary, thumb, year, addedAt, index, parentIndex
            case duration, viewOffset, viewCount, lastViewedAt, Genre, Media, Chapter
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ratingKey = try c.decodeLenientString(forKey: .ratingKey)
            parentRatingKey = try? c.decodeLenientString(forKey: .parentRatingKey)
            title = try? c.decodeIfPresent(String.self, forKey: .title)
            parentTitle = try? c.decodeIfPresent(String.self, forKey: .parentTitle)
            summary = try? c.decodeIfPresent(String.self, forKey: .summary)
            thumb = try? c.decodeIfPresent(String.self, forKey: .thumb)
            year = c.lenientInt(.year)
            addedAt = c.lenientInt(.addedAt)
            index = c.lenientInt(.index)
            parentIndex = c.lenientInt(.parentIndex)
            duration = c.lenientInt(.duration)
            viewOffset = c.lenientInt(.viewOffset)
            viewCount = c.lenientInt(.viewCount)
            lastViewedAt = c.lenientInt(.lastViewedAt)
            Genre = try? c.decodeIfPresent([Tag].self, forKey: .Genre)
            Media = try? c.decodeIfPresent([MediaInfo].self, forKey: .Media)
            Chapter = try? c.decodeIfPresent([Mark].self, forKey: .Chapter)
        }
    }
}
