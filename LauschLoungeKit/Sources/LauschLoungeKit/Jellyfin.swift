import Foundation

/// Jellyfin servers; Lausch Lounge takes their music.
public enum Jellyfin {
    public static let provider = "jellyfin"
    static let ticksPerSecond = 10_000_000.0
    /// Fields the lists leave out unless asked; the media sources carry the file size.
    static let fields = "Genres,DateCreated,ChildCount,ProductionYear,MediaSources"

    /// A signed-in user on one server.
    public struct Session: Sendable, Equatable {
        public let userId: String
        public let token: String
        public let serverName: String?
    }

    /// One page of a list; the server counts the whole list.
    public struct Page: Sendable, Equatable {
        public let items: [MediaItem]
        public let nextOffset: Int?
    }

    public struct SearchResults: Sendable, Equatable {
        public let artists: [MediaItem]
        public let albums: [MediaItem]
        public let tracks: [MediaItem]
    }

    public enum AlbumOrder: Sendable {
        case title, newest, recent, frequent

        var query: [String: String] {
            switch self {
            case .title: ["SortBy": "SortName", "SortOrder": "Ascending"]
            case .newest: ["SortBy": "DateCreated", "SortOrder": "Descending"]
            case .recent: ["SortBy": "DatePlayed", "SortOrder": "Descending", "Filters": "IsPlayed"]
            case .frequent: ["SortBy": "PlayCount", "SortOrder": "Descending", "Filters": "IsPlayed"]
            }
        }
    }

    /// The header Jellyfin reads to know the client and, once signed in, the user.
    static func authorization(deviceId: String, token: String?) -> String {
        var parts = [
            #"Client="Lausch Lounge""#, #"Device="iPhone""#, #"DeviceId="\#(deviceId)""#, #"Version="1""#,
        ]
        if let token { parts.append(#"Token="\#(token)""#) }
        return "MediaBrowser " + parts.joined(separator: ", ")
    }

    /// The id of the named user in the server's user list; nil when there is none of that name.
    public static func userId(named name: String, from data: Data) throws -> String? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try JSONDecoder().decode([RawAuth.User].self, from: data)
            .first { ($0.Name ?? "").compare(wanted, options: .caseInsensitive) == .orderedSame }?.Id
    }

    public static func session(from data: Data) throws -> Session {
        let raw = try JSONDecoder().decode(RawAuth.self, from: data)
        guard !raw.AccessToken.isEmpty else { throw MAError.unexpectedResponse }
        return Session(userId: raw.User.Id, token: raw.AccessToken, serverName: raw.User.ServerName)
    }

    public static func page(from data: Data, offset: Int) throws -> Page {
        let raw = try JSONDecoder().decode(RawItems.self, from: data)
        let entries = raw.Items ?? []
        let next = offset + entries.count
        return Page(items: entries.compactMap(\.value?.mediaItem), nextOffset: next < (raw.TotalRecordCount ?? next) && !entries.isEmpty ? next : nil)
    }

    /// Items of a list, whether the server wraps them or sends a bare array.
    public static func items(from data: Data) throws -> [MediaItem] {
        if let bare = try? JSONDecoder().decode([Lossy<RawItem>].self, from: data) { return bare.compactMap(\.value?.mediaItem) }
        return (try JSONDecoder().decode(RawItems.self, from: data).Items ?? []).compactMap(\.value?.mediaItem)
    }

    public static func search(from data: Data) throws -> SearchResults {
        let found = try items(from: data)
        return SearchResults(
            artists: found.filter { $0.mediaType == .artist },
            albums: found.filter { $0.mediaType == .album },
            tracks: found.filter { $0.mediaType == .track }
        )
    }

    public static func uri(_ type: MediaType, _ id: String) -> String { "\(provider)://\(type.rawValue)/\(id)" }

    /// The path is the id of the item that holds the picture.
    static func image(_ id: String?) -> MediaImage? {
        id.flatMap { $0.isEmpty ? nil : MediaImage(type: "thumb", path: $0, provider: provider) }
    }
}

/// Browses and streams the music of one Jellyfin server for one user.
public struct JellyfinClient: Sendable {
    public let base: URL
    private let userId: String
    let token: String
    private let deviceId: String
    private let session: URLSession

    public init(base: URL, userId: String, token: String, deviceId: String, session: URLSession = .shared) {
        self.base = base
        self.userId = userId
        self.token = token
        self.deviceId = deviceId
        self.session = session
    }

    /// Signs in with name and password; only the token is kept afterwards.
    public static func signIn(base: URL, user: String, password: String, deviceId: String, session: URLSession = .shared) async throws -> Jellyfin.Session {
        var request = URLRequest(url: base.appending(path: "Users/AuthenticateByName"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Jellyfin.authorization(deviceId: deviceId, token: nil), forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(["Username": user, "Pw": password])
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return try Jellyfin.session(from: data)
    }

    /// Signs in with a key made in the server's dashboard; a key belongs to no user, so the named one is looked up.
    /// Returns nil when the server has no user of that name.
    public static func signIn(base: URL, apiKey: String, user: String, deviceId: String, session: URLSession = .shared) async throws -> Jellyfin.Session? {
        guard let request = usersRequest(base: base, apiKey: apiKey, deviceId: deviceId) else { throw MAError.invalidAddress }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return try Jellyfin.userId(named: user, from: data).map { Jellyfin.Session(userId: $0, token: apiKey, serverName: nil) }
    }

    static func usersRequest(base: URL, apiKey: String, deviceId: String) -> URLRequest? {
        var request = URLRequest(url: base.appending(path: "Users"), timeoutInterval: 20)
        request.setValue(Jellyfin.authorization(deviceId: deviceId, token: apiKey), forHTTPHeaderField: "Authorization")
        return request
    }

    public func albums(_ order: Jellyfin.AlbumOrder, start: Int = 0, limit: Int = 60) async throws -> Jellyfin.Page {
        let query = order.query.merging(["IncludeItemTypes": "MusicAlbum", "Recursive": "true"]) { $1 }
        return try Jellyfin.page(from: try await load("Items", query, start: start, limit: limit), offset: start)
    }

    public func artists(start: Int = 0, limit: Int = 100) async throws -> Jellyfin.Page {
        guard let request = artistsRequest(start: start, limit: limit) else { throw MAError.unexpectedResponse }
        return try Jellyfin.page(from: try await send(request), offset: start)
    }

    /// From the item index: the server's own artist list takes over a minute on large libraries.
    func artistsRequest(start: Int, limit: Int) -> URLRequest? {
        request("Items", ["IncludeItemTypes": "MusicArtist", "Recursive": "true", "SortBy": "SortName"], start: start, limit: limit)
    }

    public func albums(artist id: String) async throws -> [MediaItem] {
        try Jellyfin.items(from: try await load("Items", [
            "AlbumArtistIds": id, "IncludeItemTypes": "MusicAlbum", "Recursive": "true", "SortBy": "ProductionYear,SortName", "SortOrder": "Descending",
        ]))
    }

    public func tracks(album id: String) async throws -> [MediaItem] {
        try Jellyfin.items(from: try await load("Items", ["ParentId": id, "IncludeItemTypes": "Audio", "SortBy": "ParentIndexNumber,IndexNumber,SortName"]))
    }

    /// The most played tracks of an artist.
    public func topTracks(artist id: String, limit: Int = 50) async throws -> [MediaItem] {
        try Jellyfin.items(from: try await load("Items", [
            "ArtistIds": id, "IncludeItemTypes": "Audio", "Recursive": "true", "SortBy": "PlayCount,SortName", "SortOrder": "Descending",
        ], start: 0, limit: limit))
    }

    /// Playlists of music only; Jellyfin keeps video playlists in the same list.
    public func playlists() async throws -> [MediaItem] {
        try Jellyfin.items(from: try await load("Items", ["IncludeItemTypes": "Playlist", "MediaTypes": "Audio", "Recursive": "true", "SortBy": "SortName"]))
    }

    public func tracks(playlist id: String) async throws -> [MediaItem] {
        try Jellyfin.items(from: try await load("Playlists/\(id)/Items", [:])).filter { $0.mediaType == .track }
    }

    /// Albums and tracks marked with a heart.
    public func favorites() async throws -> (albums: [MediaItem], tracks: [MediaItem]) {
        let found = try Jellyfin.items(from: try await load("Items", ["Filters": "IsFavorite", "IncludeItemTypes": "MusicAlbum,Audio", "Recursive": "true", "SortBy": "SortName"], start: 0, limit: 100))
        return (found.filter { $0.mediaType == .album }, found.filter { $0.mediaType == .track })
    }

    public func search(_ query: String, limit: Int = 30) async throws -> Jellyfin.SearchResults {
        try Jellyfin.search(from: try await load("Items", ["searchTerm": query, "IncludeItemTypes": "MusicArtist,MusicAlbum,Audio", "Recursive": "true"], start: 0, limit: limit))
    }

    /// Tracks the server mixes from this one by genre and artist.
    public func similarTracks(to item: MediaItem, limit: Int = 30) async throws -> [MediaItem] {
        guard item.provider == Jellyfin.provider else { return [] }
        return try Jellyfin.items(from: try await load("Items/\(item.itemId)/InstantMix", ["Limit": String(limit)])).filter { $0.mediaType == .track }
    }

    /// Counts a track as played on the server, with the time it was heard.
    public func markPlayed(_ item: MediaItem, at date: Date = .now) async throws {
        let stamp = ISO8601DateFormatter().string(from: date)
        guard var request = request("UserPlayedItems/\(item.itemId)", ["datePlayed": stamp]) else { throw MAError.unexpectedResponse }
        request.httpMethod = "POST"
        _ = try await send(request)
    }

    /// The original file, untouched by the transcoder.
    public func streamURL(for item: MediaItem) -> URL? {
        guard item.provider == Jellyfin.provider, item.mediaType == .track else { return nil }
        return url("Audio/\(item.itemId)/stream", ["static": "true", "ApiKey": token])
    }

    /// The track as MP3 at the given bitrate, for smaller downloads.
    public func transcodedURL(for item: MediaItem, kbps: Int = 192) -> URL? {
        guard item.provider == Jellyfin.provider, item.mediaType == .track else { return nil }
        return url("Audio/\(item.itemId)/stream.mp3", ["audioCodec": "mp3", "audioBitRate": String(kbps * 1000), "ApiKey": token])
    }

    /// Covers need no login on Jellyfin, so the token stays out of the address.
    public func imageURL(itemId: String, size: Int) -> URL? {
        url("Items/\(itemId)/Images/Primary", ["fillWidth": String(size), "fillHeight": String(size), "quality": "90"])
    }

    func url(_ path: String, _ parameters: [String: String]) -> URL? {
        guard var parts = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = parameters.isEmpty ? nil : parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url
    }

    func request(_ path: String, _ parameters: [String: String], start: Int? = nil, limit: Int? = nil) -> URLRequest? {
        var query = parameters.merging(["userId": userId]) { a, _ in a }
        if path == "Items" || path.hasPrefix("Artists") || path.hasPrefix("Playlists") {
            query["Fields"] = query["Fields"] ?? Jellyfin.fields
            query["EnableUserData"] = "true"
        }
        if let start { query["StartIndex"] = String(start) }
        if let limit { query["Limit"] = String(limit) }
        guard let url = url(path, query) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(Jellyfin.authorization(deviceId: deviceId, token: token), forHTTPHeaderField: "Authorization")
        return request
    }

    func load(_ path: String, _ parameters: [String: String], start: Int? = nil, limit: Int? = nil) async throws -> Data {
        guard let request = request(path, parameters, start: start, limit: limit) else { throw MAError.unexpectedResponse }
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

struct RawAuth: Decodable {
    struct User: Decodable { let Id: String; let Name: String?; let ServerName: String? }
    let User: User
    let AccessToken: String
}

struct RawItems: Decodable {
    let Items: [Lossy<RawItem>]?
    let TotalRecordCount: Int?
}

/// One entry of a Jellyfin list, every field optional except id and type.
struct RawItem: Decodable {
    struct NameId: Decodable { let Name: String?; let Id: String }
    struct Usage: Decodable { let PlayCount: Int?; let LastPlayedDate: String?; let IsFavorite: Bool? }
    struct Source: Decodable { let Size: Int64? }

    let Id: String
    let type: String
    let Name: String?
    let Overview: String?
    let RunTimeTicks: Int64?
    let ProductionYear: Int?
    let IndexNumber: Int?
    let ParentIndexNumber: Int?
    let ChildCount: Int?
    let DateCreated: String?
    let Genres: [String]?
    let mediaTypeName: String?
    let Album: String?
    let AlbumId: String?
    let AlbumPrimaryImageTag: String?
    let AlbumArtists: [Lossy<NameId>]?
    let ArtistItems: [Lossy<NameId>]?
    let ImageTags: [String: String]?
    let UserData: Usage?
    let MediaSources: [Lossy<Source>]?
    let NormalizationGain: Double?

    enum CodingKeys: String, CodingKey {
        case Id, type = "Type", Name, Overview, RunTimeTicks, ProductionYear, IndexNumber, ParentIndexNumber, ChildCount, DateCreated, Genres
        case mediaTypeName = "MediaType", Album, AlbumId, AlbumPrimaryImageTag, AlbumArtists, ArtistItems, ImageTags, UserData, MediaSources, NormalizationGain
    }

    private var kind: MediaType? {
        switch type {
        case "Audio": .track
        case "MusicAlbum": .album
        case "MusicArtist": .artist
        case "Playlist" where mediaTypeName == nil || mediaTypeName == "Audio": .playlist
        default: nil
        }
    }

    var mediaItem: MediaItem? {
        guard let kind else { return nil }
        let provider = Jellyfin.provider
        func reference(_ entry: NameId, _ type: MediaType) -> ItemReference {
            ItemReference(itemId: entry.Id, provider: provider, name: entry.Name ?? "", uri: Jellyfin.uri(type, entry.Id), mediaType: type)
        }
        let artists = (kind == .track ? (ArtistItems ?? AlbumArtists) : AlbumArtists ?? ArtistItems)?.compactMap(\.value).map { reference($0, .artist) } ?? []
        let ownImage = ImageTags?["Primary"] != nil ? Id : nil
        let picture = ownImage ?? (AlbumPrimaryImageTag != nil ? AlbumId : nil)
        let details = ItemDetails(
            description: Overview.flatMap { $0.isEmpty ? nil : $0 }, genres: Genres ?? [],
            bytes: MediaSources?.lazy.compactMap(\.value?.Size).first,
            added: ISODate.parse(DateCreated), plays: UserData?.PlayCount, lastPlayed: ISODate.parse(UserData?.LastPlayedDate),
            tracks: kind == .album || kind == .playlist ? ChildCount : nil,
            gain: kind == .track ? NormalizationGain : nil, albumGain: kind == .album ? NormalizationGain : nil
        )
        let album = kind == .track ? AlbumId.map {
            ItemReference(itemId: $0, provider: provider, name: Album ?? "", uri: Jellyfin.uri(.album, $0), mediaType: .album, image: Jellyfin.image(AlbumPrimaryImageTag != nil ? $0 : nil))
        } : nil
        return MediaItem(
            itemId: Id, provider: provider, name: Name ?? "", uri: Jellyfin.uri(kind, Id), mediaType: kind,
            images: [Jellyfin.image(picture)].compactMap { $0 }, artists: kind == .artist ? [] : artists, album: album,
            duration: kind == .artist ? nil : RunTimeTicks.map { Double($0) / Jellyfin.ticksPerSecond },
            providerMappings: [ProviderMapping(itemId: Id, providerDomain: provider, providerInstance: provider, url: kind == .track ? Id : nil)],
            details: details, year: ProductionYear, trackNumber: kind == .track ? IndexNumber : nil, discNumber: kind == .track ? ParentIndexNumber : nil
        )
    }
}
