import Foundation

// Library, progress, search and streaming straight from Audiobookshelf, mapped onto the app's MediaItem.

public extension AudiobookshelfClient {
    /// Provider name and domain of every item mapped from Audiobookshelf.
    static let provider = "abs"

    /// A library on the server.
    struct Library: Decodable, Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let mediaType: String
    }

    /// One page of a paged list.
    struct Page<Element: Sendable>: Sendable {
        public let items: [Element]
        public let total: Int
        public let page: Int
        public let limit: Int

        /// Whether a later page holds more entries.
        public var hasMore: Bool { limit > 0 && (page + 1) * limit < total }
    }

    /// The listener's progress in one book.
    struct Progress: Decodable, Sendable, Hashable {
        /// The server's own key for this progress, which hiding and discarding need.
        public var id: String?
        public let libraryItemId: String
        public let currentTime: Double
        public let duration: Double
        public let progress: Double
        public let isFinished: Bool
        /// Milliseconds since 1970.
        public let lastUpdate: Int64?
        public var started: Date?
        public var finished: Date?
        /// Taken out of "Continue Listening"; the server clears it once the position moves again.
        public var hidden = false

        public init(libraryItemId: String, currentTime: Double, duration: Double, progress: Double, isFinished: Bool, lastUpdate: Int64? = nil) {
            self.libraryItemId = libraryItemId
            self.currentTime = currentTime
            self.duration = duration
            self.progress = progress
            self.isFinished = isFinished
            self.lastUpdate = lastUpdate
        }

        enum CodingKeys: String, CodingKey { case id, libraryItemId, currentTime, duration, progress, isFinished, lastUpdate, startedAt, finishedAt, hideFromContinueListening }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try? c.decodeIfPresent(String.self, forKey: .id)
            libraryItemId = try c.decode(String.self, forKey: .libraryItemId)
            currentTime = (try? c.decodeIfPresent(Double.self, forKey: .currentTime)) ?? 0
            duration = (try? c.decodeIfPresent(Double.self, forKey: .duration)) ?? 0
            progress = (try? c.decodeIfPresent(Double.self, forKey: .progress)) ?? 0
            isFinished = (try? c.decodeIfPresent(Bool.self, forKey: .isFinished)) ?? false
            lastUpdate = try? c.decodeIfPresent(Int64.self, forKey: .lastUpdate)
            started = (try? c.decodeIfPresent(Double.self, forKey: .startedAt)).flatMap { $0 }.map { Date(timeIntervalSince1970: $0 / 1000) }
            finished = (try? c.decodeIfPresent(Double.self, forKey: .finishedAt)).flatMap { $0 }.map { Date(timeIntervalSince1970: $0 / 1000) }
            hidden = (try? c.decodeIfPresent(Bool.self, forKey: .hideFromContinueListening)) ?? false
        }

        public var resumePositionMs: Int { Int((currentTime * 1000).rounded()) }
    }

    /// A book with everything needed to show and play it.
    struct Book: Codable, Sendable, Equatable {
        public let item: MediaItem
        public let libraryId: String?
        /// Audio files in playing order.
        public let audioFiles: [AudioFile]
    }

    /// One file of a book to play in a row, with where it starts within the whole book.
    struct StreamTrack: Sendable, Hashable {
        public let index: Int
        public let ino: String
        /// Seconds from the start of the book.
        public let startOffset: Double
        public let duration: Double
        public let mimeType: String?
    }

    /// A row of the server's home page, such as "Continue Listening".
    struct Shelf: Sendable, Hashable, Identifiable {
        public let id: String
        public let label: String
        public let books: [MediaItem]
    }

    /// Hits of a library search.
    struct SearchHits: Sendable, Hashable {
        public let books: [MediaItem]
        public let series: [AudiobookSeries]
        public let authors: [String]
        public let narrators: [String]

        public var isEmpty: Bool { books.isEmpty && series.isEmpty && authors.isEmpty && narrators.isEmpty }
    }

    // MARK: Requests

    func librariesRequest() -> URLRequest { request(path: "/api/libraries") }

    /// Newest first, so "Recently Added" is the start of the list; the other orders sort on the device.
    func booksRequest(library: String, page: Int, limit: Int) -> URLRequest {
        request(path: "/api/libraries/\(library)/items", query: [
            "limit": "\(limit)", "page": "\(page)", "sort": "addedAt", "desc": "1", "minified": "1"
        ])
    }

    func seriesRequest(library: String, page: Int, limit: Int) -> URLRequest {
        request(path: "/api/libraries/\(library)/series", query: ["limit": "\(limit)", "page": "\(page)"])
    }

    func personalizedRequest(library: String) -> URLRequest { request(path: "/api/libraries/\(library)/personalized") }

    func inProgressRequest() -> URLRequest { request(path: "/api/me/items-in-progress") }

    func meRequest() -> URLRequest { request(path: "/api/me") }

    /// The server keeps the listener's choice, so the web player hides the same series.
    func continueSeriesRequest(seriesId: String, hidden: Bool) -> URLRequest {
        request(path: "/api/me/series/\(seriesId)/\(hidden ? "remove-from" : "readd-to")-continue-listening")
    }

    func bookRequest(itemId: String) -> URLRequest { request(path: "/api/items/\(itemId)", query: ["expanded": "1"]) }

    func progressRequest(itemId: String) -> URLRequest { request(path: "/api/me/progress/\(itemId)") }

    func hideFromContinueListeningRequest(progressId: String) -> URLRequest {
        request(path: "/api/me/progress/\(progressId)/remove-from-continue-listening")
    }

    /// Deletes the progress, so the book counts as never started.
    func discardProgressRequest(progressId: String) -> URLRequest {
        var request = request(path: "/api/me/progress/\(progressId)")
        request.httpMethod = "DELETE"
        return request
    }

    func searchRequest(library: String, query: String, limit: Int = 25) -> URLRequest {
        request(path: "/api/libraries/\(library)/search", query: ["q": query, "limit": "\(limit)"])
    }

    /// The PATCH that stores a listening position; finishing sets the progress to 1.
    func progressUpdateRequest(itemId: String, currentTime: Double, duration: Double, isFinished: Bool = false) -> URLRequest {
        var request = self.request(path: "/api/me/progress/\(itemId)")
        request.httpMethod = "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let share = isFinished ? 1 : (duration > 0 ? min(max(currentTime / duration, 0), 1) : 0)
        let body = ProgressBody(currentTime: currentTime, duration: duration, progress: share, isFinished: isFinished)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try? encoder.encode(body)
        return request
    }

    /// A plain address for AVPlayer: the server accepts the key as `token` query parameter and answers range requests.
    func streamURL(itemId: String, ino: String) -> URL {
        base.appending(path: "/api/items/\(itemId)/file/\(ino)").appending(queryItems: [URLQueryItem(name: "token", value: key)])
    }

    /// The same file signed with a header instead, for players that take a request.
    func streamRequest(itemId: String, ino: String) -> URLRequest {
        request(path: "/api/items/\(itemId)/file/\(ino)", timeout: 60)
    }

    // MARK: Network

    /// Libraries holding books; podcast libraries are left out.
    func libraries() async throws -> [Library] {
        try Self.libraries(from: await load(librariesRequest()))
    }

    func books(library: String, page: Int = 0, limit: Int = 100, progress: [String: Progress] = [:]) async throws -> Page<MediaItem> {
        try Self.books(from: await load(booksRequest(library: library, page: page, limit: limit)), progress: progress)
    }

    /// Every book of a library, page by page.
    func allBooks(library: String, pageSize: Int = 200, progress: [String: Progress] = [:]) async throws -> [MediaItem] {
        var result: [MediaItem] = []
        var page = 0
        while true {
            let next = try await books(library: library, page: page, limit: pageSize, progress: progress)
            result += next.items
            guard next.hasMore, !next.items.isEmpty else { return result }
            page += 1
        }
    }

    func series(library: String, page: Int = 0, limit: Int = 50, progress: [String: Progress] = [:]) async throws -> Page<AudiobookSeries> {
        try Self.series(from: await load(seriesRequest(library: library, page: page, limit: limit)), progress: progress)
    }

    func allSeries(library: String, pageSize: Int = 100, progress: [String: Progress] = [:]) async throws -> [AudiobookSeries] {
        var result: [AudiobookSeries] = []
        var page = 0
        while true {
            let next = try await series(library: library, page: page, limit: pageSize, progress: progress)
            result += next.items
            guard next.hasMore, !next.items.isEmpty else { return result }
            page += 1
        }
    }

    /// The server's home rows of books; author rows are left out.
    func shelves(library: String, progress: [String: Progress] = [:]) async throws -> [Shelf] {
        try Self.shelves(from: await load(personalizedRequest(library: library)), progress: progress)
    }

    /// Books started but not finished, most recent first, with their positions.
    func continueListening() async throws -> [MediaItem] {
        async let items = load(inProgressRequest())
        async let me = load(meRequest())
        let progress = try Self.mediaProgress(from: await me)
        return try Self.inProgress(from: await items, progress: progress)
    }

    /// Series the listener took out of "Continue Series".
    func hiddenSeries() async throws -> Set<String> {
        try Self.hiddenSeries(from: await load(meRequest()))
    }

    /// Hides a series from "Continue Series" or brings it back; answers the list as the server now has it.
    func setSeries(_ seriesId: String, hidden: Bool) async throws -> Set<String> {
        try Self.hiddenSeries(from: await load(continueSeriesRequest(seriesId: seriesId, hidden: hidden)))
    }

    /// Every progress of the listener, keyed by library item id.
    func mediaProgress() async throws -> [String: Progress] {
        try Self.mediaProgress(from: await load(meRequest()))
    }

    /// The progress of one book, or nil when it was never started.
    func progress(itemId: String) async throws -> Progress? {
        let (data, response) = try await session.data(for: progressRequest(itemId: itemId))
        if (response as? HTTPURLResponse)?.statusCode == 404 { return nil }
        try Self.check(response)
        return try JSONDecoder().decode(Progress.self, from: data)
    }

    /// Takes a book out of "Continue Listening"; one without progress is not in it anyway.
    func hideFromContinueListening(itemId: String) async throws {
        guard let id = try await progress(itemId: itemId)?.id else { return }
        let (_, response) = try await session.data(for: hideFromContinueListeningRequest(progressId: id))
        try Self.check(response)
    }

    /// Forgets where the listener stands in a book.
    func discardProgress(itemId: String) async throws {
        guard let id = try await progress(itemId: itemId)?.id else { return }
        let (_, response) = try await session.data(for: discardProgressRequest(progressId: id))
        try Self.check(response)
    }

    func updateProgress(itemId: String, currentTime: Double, duration: Double, isFinished: Bool = false) async throws {
        let (_, response) = try await session.data(for: progressUpdateRequest(itemId: itemId, currentTime: currentTime, duration: duration, isFinished: isFinished))
        try Self.check(response)
    }

    /// One book in full, with chapters, description and files.
    func batchRequest(itemIds: [String]) -> URLRequest {
        var request = request(path: "/api/items/batch/get")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["libraryItemIds": itemIds])
        return request
    }

    /// Many books in full at once, with chapters and files.
    func books(itemIds: [String]) async throws -> [Book] {
        try Self.books(fromBatch: await load(batchRequest(itemIds: itemIds)))
    }

    func book(itemId: String, progress: Progress? = nil) async throws -> Book {
        try Self.book(from: await load(bookRequest(itemId: itemId)), progress: progress)
    }

    func search(library: String, query: String, progress: [String: Progress] = [:]) async throws -> SearchHits {
        try Self.search(from: await load(searchRequest(library: library, query: query)), progress: progress)
    }

    // MARK: Parsing

    static func libraries(from data: Data) throws -> [Library] {
        try JSONDecoder().decode(LibrariesDTO.self, from: data).libraries.filter { $0.mediaType == "book" }
    }

    static func books(from data: Data, progress: [String: Progress] = [:]) throws -> Page<MediaItem> {
        let dto = try JSONDecoder().decode(PageDTO<LibraryItemDTO>.self, from: data)
        let items = dto.results.compactMap(\.value).filter(\.isBook).map { $0.mediaItem(progress: progress[$0.id]) }
        return Page(items: items, total: dto.total ?? items.count, page: dto.page ?? 0, limit: dto.limit ?? items.count)
    }

    static func series(from data: Data, progress: [String: Progress] = [:]) throws -> Page<AudiobookSeries> {
        let dto = try JSONDecoder().decode(PageDTO<SeriesDTO>.self, from: data)
        let items = dto.results.compactMap(\.value).map { $0.series(progress: progress) }
        return Page(items: items, total: dto.total ?? items.count, page: dto.page ?? 0, limit: dto.limit ?? items.count)
    }

    static func shelves(from data: Data, progress: [String: Progress] = [:]) throws -> [Shelf] {
        try JSONDecoder().decode([Lossy<ShelfDTO>].self, from: data).compactMap(\.value).compactMap { shelf in
            guard shelf.type == "book" else { return nil }
            let books = shelf.entities.compactMap(\.value).filter(\.isBook).map { $0.mediaItem(progress: progress[$0.id]) }
            return Shelf(id: shelf.id, label: shelf.label, books: books)
        }
    }

    static func inProgress(from data: Data, progress: [String: Progress] = [:]) throws -> [MediaItem] {
        try JSONDecoder().decode(InProgressDTO.self, from: data).libraryItems.compactMap(\.value).filter(\.isBook)
            .filter { progress[$0.id]?.hidden != true }
            .map { $0.mediaItem(progress: progress[$0.id]) }
    }

    static func hiddenSeries(from data: Data) throws -> Set<String> {
        Set(try JSONDecoder().decode(HiddenSeriesDTO.self, from: data).seriesHideFromContinueListening ?? [])
    }

    static func mediaProgress(from data: Data) throws -> [String: Progress] {
        let list = try JSONDecoder().decode(MeDTO.self, from: data).mediaProgress.compactMap(\.value)
        return Dictionary(list.map { ($0.libraryItemId, $0) }, uniquingKeysWith: { a, b in (a.lastUpdate ?? 0) >= (b.lastUpdate ?? 0) ? a : b })
    }

    static func book(from data: Data, progress: Progress? = nil) throws -> Book {
        let dto = try JSONDecoder().decode(LibraryItemDTO.self, from: data)
        return Book(item: dto.mediaItem(progress: progress), libraryId: dto.libraryId, audioFiles: try audioFiles(from: data))
    }

    /// Every readable book of a batch answer; one that does not read leaves the others standing.
    static func books(fromBatch data: Data) throws -> [Book] {
        let items = try JSONDecoder().decode(BatchDTO<Lossy<LibraryItemDTO>>.self, from: data).libraryItems
        let files = try JSONDecoder().decode(BatchDTO<Lossy<FilesDTO>>.self, from: data).libraryItems
        return zip(items, files).compactMap { item, files in
            guard let dto = item.value, dto.isBook else { return nil }
            return Book(item: dto.mediaItem(progress: nil), libraryId: dto.libraryId,
                        audioFiles: (files.value?.media.audioFiles ?? []).compactMap(\.value).sorted { $0.index < $1.index })
        }
    }

    static func search(from data: Data, progress: [String: Progress] = [:]) throws -> SearchHits {
        let dto = try JSONDecoder().decode(SearchDTO.self, from: data)
        return SearchHits(
            books: dto.book.compactMap(\.value?.libraryItem).filter(\.isBook).map { $0.mediaItem(progress: progress[$0.id]) },
            series: dto.series.compactMap(\.value).map { $0.series.with(books: $0.books, progress: progress) },
            authors: dto.authors.compactMap(\.value?.name),
            narrators: dto.narrators.compactMap(\.value?.name)
        )
    }

    /// The files in playing order, each with its start within the book from the summed durations before it.
    static func streamTracks(_ files: [AudioFile]) -> [StreamTrack] {
        var offset = 0.0
        return files.sorted { $0.index < $1.index }.map { file in
            let duration = file.duration ?? 0
            defer { offset += duration }
            return StreamTrack(index: file.index, ino: file.ino, startOffset: offset, duration: duration, mimeType: file.mimeType)
        }
    }

    /// The cover path the app turns into an address later; covers need no key.
    static func coverPath(itemId: String) -> String { "/api/items/\(itemId)/cover" }

    // MARK: Plumbing

    func request(path: String, query: [String: String]) -> URLRequest {
        var request = self.request(path: path)
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.url = request.url?.appending(queryItems: items)
        return request
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try Self.check(response)
        return data
    }
}

// MARK: - Wire formats

private struct ProgressBody: Encodable {
    let currentTime: Double
    let duration: Double
    let progress: Double
    let isFinished: Bool
}

private struct LibrariesDTO: Decodable {
    let libraries: [AudiobookshelfClient.Library]
}

private struct PageDTO<Element: Decodable>: Decodable {
    let results: [Lossy<Element>]
    let total: Int?
    let limit: Int?
    let page: Int?
}

private struct InProgressDTO: Decodable {
    let libraryItems: [Lossy<LibraryItemDTO>]
}

private struct HiddenSeriesDTO: Decodable {
    let seriesHideFromContinueListening: [String]?
}

private struct MeDTO: Decodable {
    let mediaProgress: [Lossy<AudiobookshelfClient.Progress>]
}

private struct ShelfDTO: Decodable {
    let id: String
    let label: String
    let type: String
    let entities: [Lossy<LibraryItemDTO>]
}

private struct SearchDTO: Decodable {
    struct BookHit: Decodable { let libraryItem: LibraryItemDTO }
    struct SeriesHit: Decodable { let series: SeriesDTO; let books: [Lossy<LibraryItemDTO>] }
    struct Named: Decodable { let name: String }
    let book: [Lossy<BookHit>]
    let series: [Lossy<SeriesHit>]
    let authors: [Lossy<Named>]
    let narrators: [Lossy<Named>]

    enum CodingKeys: String, CodingKey { case book, series, authors, narrators }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        book = (try? c.decodeIfPresent([Lossy<BookHit>].self, forKey: .book)) ?? []
        series = (try? c.decodeIfPresent([Lossy<SeriesHit>].self, forKey: .series)) ?? []
        authors = (try? c.decodeIfPresent([Lossy<Named>].self, forKey: .authors)) ?? []
        narrators = (try? c.decodeIfPresent([Lossy<Named>].self, forKey: .narrators)) ?? []
    }
}

private struct SeriesDTO: Decodable {
    let id: String
    let name: String
    let books: [Lossy<LibraryItemDTO>]?

    func series(progress: [String: AudiobookshelfClient.Progress]) -> AudiobookSeries {
        with(books: books ?? [], progress: progress)
    }

    /// Books ordered by their number in this series; unnumbered ones keep the server's order at the end.
    func with(books: [Lossy<LibraryItemDTO>], progress: [String: AudiobookshelfClient.Progress]) -> AudiobookSeries {
        let items = books.compactMap(\.value).filter(\.isBook)
        let ordered = items.enumerated().sorted { a, b in
            switch (a.element.sequence(in: self), b.element.sequence(in: self)) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
        return AudiobookSeries(id: id, name: name, books: ordered.map { $0.mediaItem(progress: progress[$0.id]) })
    }
}

private struct BatchDTO<Element: Decodable>: Decodable {
    let libraryItems: [Element]
}

private struct FilesDTO: Decodable {
    struct Media: Decodable { let audioFiles: [Lossy<AudiobookshelfClient.AudioFile>]? }
    let media: Media
}

private struct LibraryItemDTO: Decodable {
    struct Named: Decodable { let name: String }
    struct SeriesRef: Decodable { let id: String?; let name: String; let sequence: String? }
    struct ChapterDTO: Decodable { let id: Int?; let start: Double; let end: Double?; let title: String? }

    struct Metadata: Decodable {
        let title: String?
        let authorName: String?
        let narratorName: String?
        let authors: [Named]?
        let narrators: [String]?
        let seriesName: String?
        let series: [SeriesRef]?
        let genres: [String]?
        let publishedYear: String?
        let publishedDate: String?
        let publisher: String?
        let description: String?
        let language: String?

        enum CodingKeys: String, CodingKey {
            case title, authorName, narratorName, authors, narrators, seriesName, series, genres
            case publishedYear, publishedDate, publisher, description, language
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try? c.decodeIfPresent(String.self, forKey: .title)
            authorName = try? c.decodeIfPresent(String.self, forKey: .authorName)
            narratorName = try? c.decodeIfPresent(String.self, forKey: .narratorName)
            authors = try? c.decodeIfPresent([Named].self, forKey: .authors)
            narrators = try? c.decodeIfPresent([String].self, forKey: .narrators)
            seriesName = try? c.decodeIfPresent(String.self, forKey: .seriesName)
            series = try? c.decodeIfPresent([SeriesRef].self, forKey: .series)
            genres = try? c.decodeIfPresent([String].self, forKey: .genres)
            publishedYear = try? c.decodeIfPresent(String.self, forKey: .publishedYear)
            publishedDate = try? c.decodeIfPresent(String.self, forKey: .publishedDate)
            publisher = try? c.decodeIfPresent(String.self, forKey: .publisher)
            description = try? c.decodeIfPresent(String.self, forKey: .description)
            language = try? c.decodeIfPresent(String.self, forKey: .language)
        }
    }

    struct Media: Decodable {
        let metadata: Metadata
        let duration: Double?
        let chapters: [Lossy<ChapterDTO>]?
    }

    let id: String
    let libraryId: String?
    let mediaType: String?
    let media: Media
    let size: Int64?
    let addedAt: Double?

    var isBook: Bool { mediaType == nil || mediaType == "book" }

    /// The book's number in a series: the expanded form carries it per series, the minified one only as "Name #3".
    func sequence(in series: SeriesDTO) -> Double? {
        if let ref = media.metadata.series?.first(where: { $0.id == series.id || $0.name == series.name }), let value = ref.sequence.flatMap(Double.init) {
            return value
        }
        guard let joined = media.metadata.seriesName else { return nil }
        let prefix = series.name + " #"
        for part in joined.components(separatedBy: ", ") where part.hasPrefix(prefix) {
            return Double(part.dropFirst(prefix.count))
        }
        return nil
    }

    func mediaItem(progress: AudiobookshelfClient.Progress?) -> MediaItem {
        let m = media.metadata
        let authors = m.authors.map { $0.map(\.name) } ?? Self.split(m.authorName)
        let narrators = m.narrators ?? Self.split(m.narratorName)
        let chapters = (media.chapters ?? []).compactMap(\.value).enumerated().map { index, chapter in
            Chapter(position: chapter.id ?? index, name: chapter.title ?? "", start: chapter.start, end: chapter.end)
        }
        let details = ItemDetails(
            description: m.description.flatMap { $0.isEmpty ? nil : $0 },
            genres: m.genres ?? [],
            chapters: chapters,
            releaseDate: m.publishedDate,
            bytes: size,
            added: addedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
            language: m.language.flatMap { $0.isEmpty ? nil : $0 }
        )
        let provider = AudiobookshelfClient.provider
        return MediaItem(
            itemId: id, provider: provider, name: m.title ?? "", uri: "\(provider)://audiobook/\(id)", mediaType: .audiobook,
            images: [MediaImage(type: "thumb", path: AudiobookshelfClient.coverPath(itemId: id), provider: provider)],
            duration: media.duration,
            resumePositionMs: progress?.resumePositionMs,
            fullyPlayed: progress?.isFinished,
            providerMappings: [ProviderMapping(itemId: id, providerDomain: provider, providerInstance: provider)],
            publisher: m.publisher.flatMap { $0.isEmpty ? nil : $0 },
            details: details,
            year: m.publishedYear.flatMap { Int($0.prefix(4)) },
            authors: authors,
            narrators: narrators
        )
    }

    private static func split(_ joined: String?) -> [String] {
        (joined ?? "").components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
