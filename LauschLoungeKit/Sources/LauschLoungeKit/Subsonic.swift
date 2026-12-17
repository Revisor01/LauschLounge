import Foundation
import CryptoKit

/// Servers that speak the Subsonic API, such as Navidrome, Gonic or Airsonic.
public enum Subsonic {
    public static let provider = "subsonic"
    /// The oldest version that knows token login and the ID3 lists.
    static let apiVersion = "1.16.1"
    static let clientName = "Lausch Lounge"

    /// One page of albums; the server does not count the whole list, so a full page means there may be more.
    public struct Page: Sendable, Equatable {
        public let items: [MediaItem]
        public let nextOffset: Int?
    }

    /// What a search found, grouped by kind.
    public struct SearchResults: Sendable, Equatable {
        public let artists: [MediaItem]
        public let albums: [MediaItem]
        public let tracks: [MediaItem]
    }

    /// Albums and tracks the listener starred.
    public struct Starred: Sendable, Equatable {
        public let albums: [MediaItem]
        public let tracks: [MediaItem]
    }

    public enum AlbumOrder: String, Sendable {
        case title = "alphabeticalByName"
        case newest
        case recent
        case frequent
    }

    /// How the app signs in: name and password, or a key made on the server.
    public enum Credentials: Sendable, Equatable {
        case password(user: String, password: String)
        case apiKey(String)
    }

    /// A password travels only as a salted token; a key goes alone, since the extension forbids a name beside it.
    static func authentication(_ credentials: Credentials, salt: String) -> [URLQueryItem] {
        let common = [URLQueryItem(name: "v", value: apiVersion), URLQueryItem(name: "c", value: clientName), URLQueryItem(name: "f", value: "json")]
        switch credentials {
        case let .password(user, password):
            let token = Insecure.MD5.hash(data: Data((password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
            return [URLQueryItem(name: "u", value: user), URLQueryItem(name: "t", value: token), URLQueryItem(name: "s", value: salt)] + common
        case let .apiKey(key):
            return [URLQueryItem(name: "apiKey", value: key)] + common
        }
    }

    /// The body of an answer; a failed answer becomes an error, a wrong login the credentials error.
    static func body(from data: Data) throws -> RawBody {
        let envelope = try JSONDecoder().decode(RawEnvelope.self, from: data)
        let body = envelope.response
        guard body.status == "ok" else {
            // 40 is a wrong name or password, 41 a token login the server refuses for this account, 44 a wrong key.
            if let code = body.error?.code, [40, 41, 44].contains(code) { throw MAError.invalidCredentials }
            throw MAError.server(code: body.error?.code ?? 0, details: body.error?.message ?? "")
        }
        return body
    }

    public static func albums(from data: Data, size: Int, offset: Int) throws -> Page {
        let albums = (try body(from: data).albumList2?.album ?? []).compactMap(\.value)
        return Page(items: albums.map(\.mediaItem), nextOffset: albums.count >= size ? offset + albums.count : nil)
    }

    public static func artists(from data: Data) throws -> [MediaItem] {
        (try body(from: data).artists?.index ?? []).compactMap(\.value).flatMap { ($0.artist ?? []).compactMap(\.value?.mediaItem) }
    }

    public static func artistAlbums(from data: Data) throws -> [MediaItem] {
        (try body(from: data).artist?.album ?? []).compactMap(\.value?.mediaItem)
    }

    public static func albumTracks(from data: Data) throws -> [MediaItem] {
        (try body(from: data).album?.song ?? []).compactMap(\.value?.mediaItem)
    }

    public static func playlists(from data: Data) throws -> [MediaItem] {
        (try body(from: data).playlists?.playlist ?? []).compactMap(\.value?.mediaItem)
    }

    public static func playlistTracks(from data: Data) throws -> [MediaItem] {
        (try body(from: data).playlist?.entry ?? []).compactMap(\.value?.mediaItem)
    }

    public static func search(from data: Data) throws -> SearchResults {
        let found = try body(from: data).searchResult3
        return SearchResults(
            artists: (found?.artist ?? []).compactMap(\.value?.mediaItem),
            albums: (found?.album ?? []).compactMap(\.value?.mediaItem),
            tracks: (found?.song ?? []).compactMap(\.value?.mediaItem)
        )
    }

    public static func starred(from data: Data) throws -> Starred {
        let starred = try body(from: data).starred2
        return Starred(albums: (starred?.album ?? []).compactMap(\.value?.mediaItem), tracks: (starred?.song ?? []).compactMap(\.value?.mediaItem))
    }

    /// Songs from lists such as similar or top songs, which share one shape.
    public static func songs(from data: Data) throws -> [MediaItem] {
        let body = try body(from: data)
        return (body.similarSongs2?.song ?? body.topSongs?.song ?? body.randomSongs?.song ?? []).compactMap(\.value?.mediaItem)
    }

    static func uri(_ type: MediaType, _ id: String) -> String { "\(provider)://\(type.rawValue)/\(id)" }

    static func image(_ coverArt: String?) -> MediaImage? {
        coverArt.flatMap { $0.isEmpty ? nil : MediaImage(type: "thumb", path: $0, provider: provider) }
    }
}

/// Browses and streams the music of one Subsonic server.
public struct SubsonicClient: Sendable {
    public let base: URL
    private let credentials: Subsonic.Credentials
    private let session: URLSession
    private let salt: @Sendable () -> String

    public init(base: URL, credentials: Subsonic.Credentials, session: URLSession = .shared, salt: @escaping @Sendable () -> String = { UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(12).description }) {
        self.base = base
        self.credentials = credentials
        self.session = session
        self.salt = salt
    }

    public init(base: URL, user: String, password: String, session: URLSession = .shared, salt: @escaping @Sendable () -> String = { UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(12).description }) {
        self.init(base: base, credentials: .password(user: user, password: password), session: session, salt: salt)
    }

    public init(base: URL, apiKey: String, session: URLSession = .shared) {
        self.init(base: base, credentials: .apiKey(apiKey), session: session)
    }

    /// Checks address and login; returns the server's own name where it gives one, such as "navidrome".
    @discardableResult
    public func ping() async throws -> String? {
        try Subsonic.body(from: try await load("ping")).type
    }

    public func albums(_ order: Subsonic.AlbumOrder, size: Int = 60, offset: Int = 0) async throws -> Subsonic.Page {
        try Subsonic.albums(from: try await load("getAlbumList2", ["type": order.rawValue, "size": String(size), "offset": String(offset)]), size: size, offset: offset)
    }

    public func artists() async throws -> [MediaItem] {
        try Subsonic.artists(from: try await load("getArtists"))
    }

    public func albums(artist id: String) async throws -> [MediaItem] {
        try Subsonic.artistAlbums(from: try await load("getArtist", ["id": id]))
    }

    public func tracks(album id: String) async throws -> [MediaItem] {
        try Subsonic.albumTracks(from: try await load("getAlbum", ["id": id]))
    }

    public func playlists() async throws -> [MediaItem] {
        try Subsonic.playlists(from: try await load("getPlaylists"))
    }

    public func tracks(playlist id: String) async throws -> [MediaItem] {
        try Subsonic.playlistTracks(from: try await load("getPlaylist", ["id": id]))
    }

    public func search(_ query: String, limit: Int = 10) async throws -> Subsonic.SearchResults {
        let count = String(limit)
        return try Subsonic.search(from: try await load("search3", ["query": query, "artistCount": count, "albumCount": count, "songCount": count]))
    }

    public func starred() async throws -> Subsonic.Starred {
        try Subsonic.starred(from: try await load("getStarred2"))
    }

    /// The best-known songs of an artist; empty where the server has no source for them.
    public func topTracks(artist name: String, count: Int = 50) async throws -> [MediaItem] {
        try Subsonic.songs(from: try await load("getTopSongs", ["artist": name, "count": String(count)]))
    }

    /// Songs like this one, as the server's agents know them.
    public func similarTracks(to item: MediaItem, count: Int = 30) async throws -> [MediaItem] {
        guard item.provider == Subsonic.provider else { return [] }
        return try Subsonic.songs(from: try await load("getSimilarSongs2", ["id": item.itemId, "count": String(count)]))
    }

    /// Any songs of the library, for going on where the server knows no similar ones.
    public func randomTracks(count: Int = 20) async throws -> [MediaItem] {
        try Subsonic.songs(from: try await load("getRandomSongs", ["size": String(count)]))
    }

    /// Stars from 1 to 5; nil clears them.
    public func rate(_ item: MediaItem, stars: Int?) async throws {
        _ = try Subsonic.body(from: try await load("setRating", ["id": item.itemId, "rating": String(min(5, max(0, stars ?? 0)))]))
    }

    /// Tells the server a track was heard, so its play counts and history stay right.
    public func scrobble(_ item: MediaItem, at date: Date = .now) async throws {
        _ = try Subsonic.body(from: try await load("scrobble", ["id": item.itemId, "submission": "true", "time": String(Int(date.timeIntervalSince1970 * 1000))]))
    }

    /// The original file, untouched by the server's transcoding.
    public func streamURL(for item: MediaItem) -> URL? {
        guard item.provider == Subsonic.provider, item.mediaType == .track else { return nil }
        return url("stream", ["id": item.itemId, "format": "raw"])
    }

    /// The track as MP3 at the given bitrate, for smaller downloads.
    public func transcodedURL(for item: MediaItem, kbps: Int = 192) -> URL? {
        guard item.provider == Subsonic.provider, item.mediaType == .track else { return nil }
        return url("stream", ["id": item.itemId, "format": "mp3", "maxBitRate": String(kbps)])
    }

    public func imageURL(coverArt: String, size: Int) -> URL? {
        url("getCoverArt", ["id": coverArt, "size": String(size)])
    }

    func url(_ method: String, _ parameters: [String: String] = [:]) -> URL? {
        guard var parts = URLComponents(url: base.appending(path: "rest/\(method)"), resolvingAgainstBaseURL: false) else { return nil }
        parts.queryItems = Subsonic.authentication(credentials, salt: salt())
            + parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A plus in the token or a name would read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    private func load(_ method: String, _ parameters: [String: String] = [:]) async throws -> Data {
        guard let url = url(method, parameters) else { throw MAError.unexpectedResponse }
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 20))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return data
    }
}

struct RawEnvelope: Decodable {
    let response: RawBody
    enum CodingKeys: String, CodingKey { case response = "subsonic-response" }
}

struct RawBody: Decodable {
    struct Failure: Decodable { let code: Int?; let message: String? }
    struct AlbumList: Decodable { let album: [Lossy<RawAlbum>]? }
    struct Index: Decodable { let artist: [Lossy<RawArtist>]? }
    struct Artists: Decodable { let index: [Lossy<Index>]? }
    struct ArtistWithAlbums: Decodable { let album: [Lossy<RawAlbum>]? }
    struct AlbumWithSongs: Decodable { let song: [Lossy<RawSong>]? }
    struct Playlists: Decodable { let playlist: [Lossy<RawPlaylist>]? }
    struct PlaylistWithEntries: Decodable { let entry: [Lossy<RawSong>]? }
    struct Found: Decodable { let artist: [Lossy<RawArtist>]?; let album: [Lossy<RawAlbum>]?; let song: [Lossy<RawSong>]? }
    struct Songs: Decodable { let song: [Lossy<RawSong>]? }

    let status: String
    let type: String?
    let error: Failure?
    let albumList2: AlbumList?
    let artists: Artists?
    let artist: ArtistWithAlbums?
    let album: AlbumWithSongs?
    let playlists: Playlists?
    let playlist: PlaylistWithEntries?
    let searchResult3: Found?
    let starred2: Found?
    let similarSongs2: Songs?
    let topSongs: Songs?
    let randomSongs: Songs?
}

/// Names of genres, from the newer list or the single older field.
private func genreNames(_ list: [Lossy<RawGenre>]?, _ single: String?) -> [String] {
    let names = (list ?? []).compactMap(\.value?.name).filter { !$0.isEmpty }
    if !names.isEmpty { return names }
    return single.map { [$0] }?.filter { !$0.isEmpty } ?? []
}

struct RawGenre: Decodable { let name: String? }

struct RawArtist: Decodable {
    let id: String
    let name: String?
    let coverArt: String?
    let albumCount: Int?

    var mediaItem: MediaItem {
        MediaItem(
            itemId: id, provider: Subsonic.provider, name: name ?? "", uri: Subsonic.uri(.artist, id), mediaType: .artist,
            images: [Subsonic.image(coverArt)].compactMap { $0 },
            providerMappings: [ProviderMapping(itemId: id, providerDomain: Subsonic.provider, providerInstance: Subsonic.provider)]
        )
    }
}

struct RawAlbum: Decodable {
    let id: String
    let name: String?
    let artist: String?
    let artistId: String?
    let coverArt: String?
    let songCount: Int?
    let duration: Int?
    let playCount: Int?
    let created: String?
    let played: String?
    let year: Int?
    let genre: String?
    let genres: [Lossy<RawGenre>]?
    let userRating: Int?

    var mediaItem: MediaItem {
        let artistRef = artistId.map {
            ItemReference(itemId: $0, provider: Subsonic.provider, name: artist ?? "", uri: Subsonic.uri(.artist, $0), mediaType: .artist)
        }
        let details = ItemDetails(
            genres: genreNames(genres, genre), added: ISODate.parse(created), plays: playCount, lastPlayed: ISODate.parse(played),
            tracks: songCount, rating: userRating.map { Double($0 * 2) }
        )
        return MediaItem(
            itemId: id, provider: Subsonic.provider, name: name ?? "", uri: Subsonic.uri(.album, id), mediaType: .album,
            images: [Subsonic.image(coverArt)].compactMap { $0 }, artists: artistRef.map { [$0] } ?? [],
            duration: duration.map(Double.init),
            providerMappings: [ProviderMapping(itemId: id, providerDomain: Subsonic.provider, providerInstance: Subsonic.provider)],
            details: details, year: year.flatMap { $0 > 0 ? $0 : nil }
        )
    }
}

struct RawSong: Decodable {
    struct ReplayGain: Decodable { let trackGain: Double?; let albumGain: Double?; let trackPeak: Double? }

    let id: String
    let title: String?
    let album: String?
    let albumId: String?
    let artist: String?
    let artistId: String?
    let track: Int?
    let discNumber: Int?
    let year: Int?
    let coverArt: String?
    let size: Int64?
    let duration: Int?
    let playCount: Int?
    let created: String?
    let played: String?
    let genre: String?
    let genres: [Lossy<RawGenre>]?
    let userRating: Int?
    let replayGain: ReplayGain?
    let isDir: Bool?

    var mediaItem: MediaItem? {
        guard isDir != true else { return nil }
        let artistRef = artistId.map {
            ItemReference(itemId: $0, provider: Subsonic.provider, name: artist ?? "", uri: Subsonic.uri(.artist, $0), mediaType: .artist)
        }
        let albumRef = albumId.map {
            ItemReference(itemId: $0, provider: Subsonic.provider, name: album ?? "", uri: Subsonic.uri(.album, $0), mediaType: .album, image: Subsonic.image(coverArt))
        }
        // Navidrome writes zero with a peak of one when it never measured the track.
        let measured = replayGain.map { !($0.trackGain == 0 && $0.albumGain == 0 && $0.trackPeak == 1) } ?? false
        let details = ItemDetails(
            genres: genreNames(genres, genre), bytes: size, added: ISODate.parse(created), plays: playCount, lastPlayed: ISODate.parse(played),
            gain: measured ? replayGain?.trackGain : nil, albumGain: measured ? replayGain?.albumGain : nil,
            rating: userRating.map { Double($0 * 2) }
        )
        return MediaItem(
            itemId: id, provider: Subsonic.provider, name: title ?? "", uri: Subsonic.uri(.track, id), mediaType: .track,
            images: [Subsonic.image(coverArt)].compactMap { $0 }, artists: artistRef.map { [$0] } ?? [], album: albumRef,
            duration: duration.map(Double.init),
            providerMappings: [ProviderMapping(itemId: id, providerDomain: Subsonic.provider, providerInstance: Subsonic.provider, url: id)],
            details: details, year: year.flatMap { $0 > 0 ? $0 : nil }, trackNumber: track, discNumber: discNumber
        )
    }
}

struct RawPlaylist: Decodable {
    let id: String
    let name: String?
    let songCount: Int?
    let duration: Int?
    let coverArt: String?
    let comment: String?

    var mediaItem: MediaItem {
        MediaItem(
            itemId: id, provider: Subsonic.provider, name: name ?? "", uri: Subsonic.uri(.playlist, id), mediaType: .playlist,
            images: [Subsonic.image(coverArt)].compactMap { $0 }, duration: duration.map(Double.init),
            providerMappings: [ProviderMapping(itemId: id, providerDomain: Subsonic.provider, providerInstance: Subsonic.provider)],
            details: ItemDetails(description: comment.flatMap { $0.isEmpty ? nil : $0 }, tracks: songCount)
        )
    }
}
