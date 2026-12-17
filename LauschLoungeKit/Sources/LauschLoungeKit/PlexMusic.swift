import Foundation

public extension Plex {
    /// Asks for the audio streams too, because only they carry the measured loudness.
    static let withStreams = ["includeElements": "Stream"]

    /// A mood or genre the server's music carries, with the key its filters take.
    struct Tag: Sendable, Equatable, Codable {
        public let key: String
        public let title: String

        public init(key: String, title: String) {
            self.key = key
            self.title = title
        }
    }

    enum TagKind: String, Sendable { case mood, genre }

    /// Entries without a key cannot filter and are left out.
    static func tags(from data: Data) throws -> [Tag] {
        struct Entry: Decodable {
            let key: String?
            let title: String?
            enum CodingKeys: String, CodingKey { case key, title }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                key = try? c.decodeLenientString(forKey: .key)
                title = try? c.decodeIfPresent(String.self, forKey: .title)
            }
        }
        struct Response: Decodable {
            struct Container: Decodable { let Directory: [Lossy<Entry>]? }
            let MediaContainer: Container
        }
        let entries = try JSONDecoder().decode(Response.self, from: data).MediaContainer.Directory ?? []
        return entries.compactMap { entry in
            guard let key = entry.value?.key, let title = entry.value?.title, !title.isEmpty else { return nil }
            return Tag(key: key, title: title)
        }
    }

    /// A library of the server; only music libraries are browsed.
    struct Section: Sendable, Equatable, Identifiable, Codable {
        public let key: String
        public let title: String
        public let type: String
        public let uuid: String?

        public var id: String { key }
        public var isMusic: Bool { type == "artist" }
    }

    /// One page of a long list; Plex counts the whole list so the app knows when to stop.
    struct Page: Sendable, Equatable {
        public let items: [MediaItem]
        public let offset: Int
        public let totalSize: Int
        /// Where the next page starts; counts entries that were skipped as unreadable, too.
        public let nextOffset: Int

        public var hasMore: Bool { nextOffset < totalSize }
    }

    /// What a search found in the music library, grouped by kind.
    struct SearchResults: Sendable, Equatable {
        public let artists: [MediaItem]
        public let albums: [MediaItem]
        public let tracks: [MediaItem]
        public let playlists: [MediaItem]

        public var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty }
    }

    enum AlbumSort: String, Sendable, CaseIterable {
        case title = "titleSort"
        case artist = "artist.titleSort,album.titleSort"
        case year = "year:desc"
        case recentlyAdded = "addedAt:desc"
        case recentlyPlayed = "lastViewedAt:desc"
        case mostPlayed = "viewCount:desc"
    }

    enum ArtistSort: String, Sendable, CaseIterable {
        case title = "titleSort"
        case recentlyAdded = "addedAt:desc"
    }

    /// The music libraries among the server's sections.
    static func musicSections(from data: Data) throws -> [Section] {
        struct Response: Decodable {
            struct Container: Decodable { let Directory: [Lossy<RawSection>]? }
            let MediaContainer: Container
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return (response.MediaContainer.Directory ?? []).compactMap(\.value)
            .map { Section(key: $0.key, title: $0.title ?? "", type: $0.type ?? "", uuid: $0.uuid) }
            .filter(\.isMusic)
    }

    /// A list of artists, albums, tracks or playlists; entries that cannot be read are left out.
    static func page(from data: Data) throws -> Page {
        let container = try JSONDecoder().decode(RawResponse.self, from: data).MediaContainer
        let entries = container.Metadata ?? []
        let items = entries.compactMap { $0.value?.mediaItem }
        let offset = container.offset ?? 0
        return Page(items: items, offset: offset, totalSize: container.totalSize ?? offset + entries.count, nextOffset: offset + entries.count)
    }

    /// Search hubs; hubs of other libraries such as movies are ignored.
    static func searchResults(from data: Data) throws -> SearchResults {
        struct Response: Decodable {
            struct Container: Decodable { let Hub: [Lossy<Hub>]? }
            struct Hub: Decodable { let type: String?; let Metadata: [Lossy<RawMetadata>]? }
            let MediaContainer: Container
        }
        let hubs = (try JSONDecoder().decode(Response.self, from: data).MediaContainer.Hub ?? []).compactMap(\.value)
        func items(_ type: MediaType) -> [MediaItem] {
            hubs.filter { $0.type == type.rawValue }
                .flatMap { $0.Metadata ?? [] }
                .compactMap { $0.value?.mediaItem }
                .filter { $0.mediaType == type }
        }
        return SearchResults(artists: items(.artist), albums: items(.album), tracks: items(.track), playlists: items(.playlist))
    }
}

/// Browses and streams the music of one Plex server, reached at one address.
public struct PlexMusicClient: Sendable {
    public let base: URL
    let token: String
    private let clientId: String
    private let session: URLSession

    public init(base: URL, token: String, clientId: String, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.clientId = clientId
        self.session = session
    }

    public func sections() async throws -> [Plex.Section] {
        try Plex.musicSections(from: try await load("/library/sections"))
    }

    public func artists(section: String, sort: Plex.ArtistSort = .title, start: Int = 0, size: Int = 100) async throws -> Plex.Page {
        try Plex.page(from: try await load("/library/sections/\(section)/all", ["type": "8", "sort": sort.rawValue], start: start, size: size))
    }

    public func albums(section: String, sort: Plex.AlbumSort = .title, start: Int = 0, size: Int = 100) async throws -> Plex.Page {
        try Plex.page(from: try await load("/library/sections/\(section)/all", ["type": "9", "sort": sort.rawValue], start: start, size: size))
    }

    public func recentlyAddedAlbums(section: String, size: Int = 30) async throws -> [MediaItem] {
        try await albums(section: section, sort: .recentlyAdded, start: 0, size: size).items
    }

    /// Filtered through the section, because an artist's children came back empty on Plex 1.43.
    public func albums(artist ratingKey: String, section: String) async throws -> [MediaItem] {
        try Plex.page(from: try await load("/library/sections/\(section)/all", ["type": "9", "artist.id": ratingKey, "sort": "year:desc"])).items
    }

    public func tracks(album ratingKey: String) async throws -> [MediaItem] {
        try Plex.page(from: try await load("/library/metadata/\(ratingKey)/children", Plex.withStreams)).items
    }

    /// The most played tracks of an artist first, or all of them in album order.
    public func tracks(artist ratingKey: String, section: String, popular: Bool, size: Int = 50) async throws -> [MediaItem] {
        let data = popular
            ? try await load("/library/sections/\(section)/all", ["type": "10", "artist.id": ratingKey, "sort": "ratingCount:desc"].merging(Plex.withStreams) { $1 }, start: 0, size: size)
            : try await load("/library/metadata/\(ratingKey)/allLeaves", Plex.withStreams, start: 0, size: size)
        return try Plex.page(from: data).items
    }

    /// The moods or genres the tracks of a library carry.
    public func tags(section: String, kind: Plex.TagKind) async throws -> [Plex.Tag] {
        guard let request = tagsRequest(section: section, kind: kind) else { throw MAError.unexpectedResponse }
        return try Plex.tags(from: try await send(request))
    }

    func tagsRequest(section: String, kind: Plex.TagKind) -> URLRequest? {
        request("/library/sections/\(section)/\(kind.rawValue)", ["type": "10"])
    }

    /// Tracks carrying any of the moods, within a genre if given, shuffled by the server.
    public func tracks(section: String, moods: [String], genre: String?, size: Int = 50) async throws -> [MediaItem] {
        guard let request = moodTracksRequest(section: section, moods: moods, genre: genre, size: size) else { throw MAError.unexpectedResponse }
        return try Plex.page(from: try await send(request)).items
    }

    func moodTracksRequest(section: String, moods: [String], genre: String?, size: Int) -> URLRequest? {
        var parameters = ["type": "10", "mood": moods.joined(separator: ","), "sort": "random"].merging(Plex.withStreams) { $1 }
        if let genre { parameters["genre"] = genre }
        return request("/library/sections/\(section)/all", parameters, start: 0, size: size)
    }

    /// Tracks leading step by step in sound from one track to another, both ends included, as the server's sonic analysis finds them.
    public func sonicPath(section: String, from start: String, to end: String) async throws -> [MediaItem] {
        guard let request = sonicPathRequest(section: section, from: start, to: end) else { throw MAError.unexpectedResponse }
        return try Plex.page(from: try await send(request)).items.filter { $0.mediaType == .track }
    }

    func sonicPathRequest(section: String, from start: String, to end: String) -> URLRequest? {
        request("/library/sections/\(section)/computePath", ["startID": start, "endID": end])
    }

    public func playlists(start: Int = 0, size: Int = 100) async throws -> Plex.Page {
        try Plex.page(from: try await load("/playlists", ["playlistType": "audio"], start: start, size: size))
    }

    public func tracks(playlist ratingKey: String, start: Int = 0, size: Int = 200) async throws -> Plex.Page {
        try Plex.page(from: try await load("/playlists/\(ratingKey)/items", Plex.withStreams, start: start, size: size))
    }

    public func search(_ query: String, section: String? = nil, limit: Int = 10) async throws -> Plex.SearchResults {
        var parameters = ["query": query, "limit": String(limit)]
        if let section { parameters["sectionId"] = section }
        return try Plex.searchResults(from: try await load("/hubs/search", parameters))
    }

    /// The original file for direct play; nil for items that do not come from Plex.
    public func streamURL(for item: MediaItem) -> URL? {
        guard let key = item.providerMappings.first(where: { $0.providerDomain == "plex" })?.url, key.hasPrefix("/") else { return nil }
        var parts = URLComponents(url: base.appending(path: key), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "X-Plex-Token", value: token)]
        return parts?.url
    }

    /// A track converted by the server to MP3 at its transcoder bitrate, for smaller downloads.
    public func transcodedDownloadURL(for item: MediaItem, session: String) -> URL? {
        guard item.provider == "plex", item.mediaType == .track else { return nil }
        guard var parts = URLComponents(url: base.appending(path: "/music/:/transcode/universal/start.mp3"), resolvingAgainstBaseURL: false) else { return nil }
        parts.percentEncodedPath = parts.percentEncodedPath.replacingOccurrences(of: "%3A", with: ":")
        let encode: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? $0 }
        parts.percentEncodedQuery = [
            "path=\(encode("/library/metadata/\(item.itemId)"))", "mediaIndex=0", "partIndex=0", "protocol=http",
            "directPlay=0", "directStream=0", "session=\(encode(session))", "X-Plex-Client-Identifier=\(encode(clientId))",
            "X-Plex-Product=\(encode(Plex.product))", "X-Plex-Platform=iOS", "X-Plex-Token=\(encode(token))",
        ].joined(separator: "&")
        return parts.url
    }

    /// A square cover scaled by the server, so the app does not load the full-size image.
    public func imageURL(path: String, size: Int) -> URL? {
        guard var parts = URLComponents(url: base.appending(path: "/photo/:/transcode"), resolvingAgainstBaseURL: false) else { return nil }
        parts.percentEncodedPath = parts.percentEncodedPath.replacingOccurrences(of: "%3A", with: ":")
        let encode: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? $0 }
        parts.percentEncodedQuery = [
            "width=\(size)", "height=\(size)", "minSize=1", "upscale=1", "url=\(encode(path))", "X-Plex-Token=\(encode(token))",
        ].joined(separator: "&")
        return parts.url
    }

    /// Tracks that sound like this one, nearest first, from the server's sonic analysis.
    public func similarTracks(to item: MediaItem) async throws -> [MediaItem] {
        guard let request = similarRequest(to: item) else { return [] }
        return try Plex.page(from: try await send(request)).items.filter { $0.mediaType == .track }
    }

    func similarRequest(to item: MediaItem) -> URLRequest? {
        guard item.provider == "plex", item.mediaType == .track else { return nil }
        return request("/library/metadata/\(item.itemId)/nearest", ["limit": "30", "maxDistance": "0.4"])
    }

    /// Sets the listener's rating from 0 to 10; nil clears it.
    public func rate(_ item: MediaItem, rating: Double?) async throws {
        guard let request = rateRequest(for: item, rating: rating) else { throw MAError.unexpectedResponse }
        _ = try await send(request)
    }

    func rateRequest(for item: MediaItem, rating: Double?) -> URLRequest? {
        guard item.provider == "plex" else { return nil }
        let value = rating.map { String(Int(min(10, max(0, $0)).rounded())) } ?? "-1"
        var request = request("/:/rate", ["key": item.itemId, "identifier": "com.plexapp.plugins.library", "rating": value])
        request?.httpMethod = "PUT"
        return request
    }

    func request(_ path: String, _ parameters: [String: String], start: Int? = nil, size: Int? = nil) -> URLRequest? {
        guard var parts = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false) else { return nil }
        parts.percentEncodedPath = parts.percentEncodedPath.replacingOccurrences(of: "%3A", with: ":")
        var query = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        if let start, let size {
            query += [URLQueryItem(name: "X-Plex-Container-Start", value: String(start)), URLQueryItem(name: "X-Plex-Container-Size", value: String(size))]
        }
        parts.queryItems = query.isEmpty ? nil : query
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return request
    }

    func load(_ path: String, _ parameters: [String: String] = [:], start: Int? = nil, size: Int? = nil) async throws -> Data {
        guard let request = request(path, parameters, start: start, size: size) else { throw MAError.unexpectedResponse }
        return try await send(request)
    }

    func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return data
    }
}

struct RawSection: Decodable {
    let key: String
    let title: String?
    let type: String?
    let uuid: String?

    enum CodingKeys: String, CodingKey { case key, title, type, uuid }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeLenientString(forKey: .key)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        uuid = try? c.decodeIfPresent(String.self, forKey: .uuid)
    }
}

struct RawResponse: Decodable {
    struct Container: Decodable {
        let offset: Int?
        let totalSize: Int?
        let Metadata: [Lossy<RawMetadata>]?

        enum CodingKeys: String, CodingKey { case offset, totalSize, Metadata }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            offset = c.lenientInt(.offset)
            totalSize = c.lenientInt(.totalSize)
            Metadata = try? c.decodeIfPresent([Lossy<RawMetadata>].self, forKey: .Metadata)
        }
    }

    let MediaContainer: Container
}

/// One entry of a Plex list, with every field optional except the key.
struct RawMetadata: Decodable {
    let ratingKey: String
    let type: String?
    let title: String?
    let originalTitle: String?
    let parentRatingKey: String?
    let parentTitle: String?
    let parentThumb: String?
    let grandparentRatingKey: String?
    let grandparentTitle: String?
    let grandparentThumb: String?
    let thumb: String?
    let composite: String?
    let summary: String?
    let duration: Int?
    let index: Int?
    let parentIndex: Int?
    let year: Int?
    let parentYear: Int?
    let partKey: String?
    let size: Int64?
    let addedAt: Int?
    let viewCount: Int?
    let lastViewedAt: Int?
    let leafCount: Int?
    let gain: Double?
    let albumGain: Double?
    let userRating: Double?
    let ratingCount: Int?
    let genres: [String]

    enum CodingKeys: String, CodingKey {
        case ratingKey, type, title, originalTitle, parentRatingKey, parentTitle, parentThumb
        case grandparentRatingKey, grandparentTitle, grandparentThumb, thumb, composite, summary
        case duration, index, parentIndex, year, parentYear, Media, addedAt, viewCount, lastViewedAt, leafCount, Genre, userRating, ratingCount
    }

    private struct Media: Decodable { let Part: [Lossy<Part>]? }
    private struct Part: Decodable { let key: String; let size: Int64?; let Stream: [Lossy<AudioStream>]? }
    /// Plex sends the measured loudness as text, such as "-2.14".
    private struct AudioStream: Decodable {
        let streamType: Int?
        let gain: Double?
        let albumGain: Double?

        enum CodingKeys: String, CodingKey { case streamType, gain, albumGain }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            streamType = c.lenientInt(.streamType)
            func number(_ key: CodingKeys) -> Double? {
                if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return value }
                return ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap(Double.init)
            }
            gain = number(.gain)
            albumGain = number(.albumGain)
        }
    }
    private struct Tag: Decodable { let tag: String }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ratingKey = try c.decodeLenientString(forKey: .ratingKey)
        func string(_ key: CodingKeys) -> String? {
            let value = (try? c.decodeLenientString(forKey: key)) ?? nil
            return value?.isEmpty == false ? value : nil
        }
        type = string(.type)
        title = string(.title)
        originalTitle = string(.originalTitle)
        parentRatingKey = string(.parentRatingKey)
        parentTitle = string(.parentTitle)
        parentThumb = string(.parentThumb)
        grandparentRatingKey = string(.grandparentRatingKey)
        grandparentTitle = string(.grandparentTitle)
        grandparentThumb = string(.grandparentThumb)
        thumb = string(.thumb)
        composite = string(.composite)
        summary = string(.summary)
        duration = c.lenientInt(.duration)
        index = c.lenientInt(.index)
        parentIndex = c.lenientInt(.parentIndex)
        year = c.lenientInt(.year)
        parentYear = c.lenientInt(.parentYear)
        let media = (try? c.decodeIfPresent([Lossy<Media>].self, forKey: .Media)) ?? nil
        let part = media?.lazy.compactMap { $0.value?.Part?.first?.value }.first
        partKey = part?.key
        size = part?.size
        let audio = part?.Stream?.lazy.compactMap(\.value).first { $0.streamType == 2 }
        gain = audio?.gain
        albumGain = audio?.albumGain
        addedAt = c.lenientInt(.addedAt)
        viewCount = c.lenientInt(.viewCount)
        lastViewedAt = c.lenientInt(.lastViewedAt)
        leafCount = c.lenientInt(.leafCount)
        userRating = (try? c.decodeIfPresent(Double.self, forKey: .userRating)) ?? ((try? c.decodeIfPresent(String.self, forKey: .userRating)) ?? nil).flatMap(Double.init)
        ratingCount = c.lenientInt(.ratingCount)
        genres = ((try? c.decodeIfPresent([Lossy<Tag>].self, forKey: .Genre)) ?? nil)?.compactMap(\.value?.tag) ?? []
    }

    var mediaItem: MediaItem? {
        guard let kind = type.flatMap(MediaType.init(rawValue:)), [.artist, .album, .track, .playlist].contains(kind) else { return nil }
        let seconds = duration.map { Double($0) / 1000 }
        let details = ItemDetails(
            description: summary, genres: genres, bytes: size,
            added: addedAt.map { Date(timeIntervalSince1970: Double($0)) },
            plays: viewCount, lastPlayed: lastViewedAt.map { Date(timeIntervalSince1970: Double($0)) },
            tracks: kind == .album || kind == .playlist ? leafCount : nil,
            gain: gain, albumGain: albumGain, rating: userRating, popularity: ratingCount
        )
        switch kind {
        case .track:
            let artist = grandparentRatingKey.map {
                ItemReference(itemId: $0, provider: "plex", name: originalTitle ?? grandparentTitle ?? "", uri: Self.uri(.artist, $0), mediaType: .artist, image: Self.image(grandparentThumb))
            }
            let album = parentRatingKey.map {
                ItemReference(itemId: $0, provider: "plex", name: parentTitle ?? "", uri: Self.uri(.album, $0), mediaType: .album, image: Self.image(parentThumb))
            }
            let mapping = ProviderMapping(itemId: ratingKey, providerDomain: "plex", providerInstance: "plex", url: partKey)
            return MediaItem(
                itemId: ratingKey, provider: "plex", name: title ?? "", uri: Self.uri(.track, ratingKey), mediaType: .track,
                images: [Self.image(thumb ?? parentThumb)].compactMap { $0 }, artists: artist.map { [$0] } ?? [], album: album,
                duration: seconds, providerMappings: [mapping], details: details,
                year: year ?? parentYear, trackNumber: index, discNumber: parentIndex
            )
        case .album:
            let artist = parentRatingKey.map {
                ItemReference(itemId: $0, provider: "plex", name: parentTitle ?? "", uri: Self.uri(.artist, $0), mediaType: .artist, image: Self.image(parentThumb))
            }
            return MediaItem(
                itemId: ratingKey, provider: "plex", name: title ?? "", uri: Self.uri(.album, ratingKey), mediaType: .album,
                images: [Self.image(thumb)].compactMap { $0 }, artists: artist.map { [$0] } ?? [],
                providerMappings: [ProviderMapping(itemId: ratingKey, providerDomain: "plex", providerInstance: "plex")],
                details: details, year: year
            )
        default:
            return MediaItem(
                itemId: ratingKey, provider: "plex", name: title ?? "", uri: Self.uri(kind, ratingKey), mediaType: kind,
                images: [Self.image(thumb ?? composite)].compactMap { $0 }, duration: kind == .playlist ? seconds : nil,
                providerMappings: [ProviderMapping(itemId: ratingKey, providerDomain: "plex", providerInstance: "plex")],
                details: details
            )
        }
    }

    static func uri(_ type: MediaType, _ ratingKey: String) -> String { "plex://\(type.rawValue)/\(ratingKey)" }

    static func image(_ path: String?) -> MediaImage? {
        path.map { MediaImage(type: "thumb", path: $0, provider: "plex") }
    }
}

extension KeyedDecodingContainer {
    /// Plex sends most numbers as numbers, but some versions send them as strings.
    func lenientInt(_ key: Key) -> Int? {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(String.self, forKey: key) { return Int(value) }
        return nil
    }
}
