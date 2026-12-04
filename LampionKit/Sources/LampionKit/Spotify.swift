import CryptoKit
import Foundation

/// Spotify Web API: sign-in with PKCE, the library, and Spotify Connect playback, as request builders and parsers.
public enum Spotify {
    public static let provider = "spotify"
    public static let accountsBase = URL(string: "https://accounts.spotify.com")!
    public static let apiBase = URL(string: "https://api.spotify.com/v1")!

    public static let scopes = [
        "user-library-read", "playlist-read-private", "playlist-read-collaborative", "user-read-recently-played",
        "user-top-read", "user-read-playback-state", "user-modify-playback-state", "user-read-currently-playing",
        "user-follow-read",
    ]

    /// Largest page the library endpoints accept.
    public static let maxPageLimit = 50
    /// Apps in Development Mode get at most 10 search results per type since February 2026.
    public static let maxSearchLimit = 10

    // MARK: - Sign-in

    public enum PKCE {
        private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

        /// A random verifier of 43 to 128 unreserved characters, as RFC 7636 requires.
        public static func makeVerifier(length: Int = 64) -> String {
            let count = min(max(length, 43), 128)
            var generator = SystemRandomNumberGenerator()
            return String((0..<count).map { _ in alphabet[Int(generator.next(upperBound: UInt(alphabet.count)))] })
        }

        /// The S256 challenge: base64url of the verifier's SHA-256, without padding.
        public static func challenge(for verifier: String) -> String {
            Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
        }

        /// A random value that ties the callback to the request.
        public static func makeState() -> String { makeVerifier(length: 43) }
    }

    public static func authorizeURL(clientId: String, redirectURI: String, codeChallenge: String, state: String, scopes: [String] = scopes) -> URL {
        var components = URLComponents(url: accountsBase.appending(path: "authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
        ]
        return components.url!
    }

    /// The code from the redirect, once its state matches the one sent.
    public static func authorizationCode(from callback: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == expectedState else { throw SpotifyError.stateMismatch }
        if let error = value("error") { throw SpotifyError.authorizationDenied(error) }
        guard let code = value("code"), !code.isEmpty else { throw SpotifyError.invalidResponse }
        return code
    }

    public static func tokenRequest(code: String, redirectURI: String, clientId: String, codeVerifier: String) -> URLRequest {
        formRequest([
            ("grant_type", "authorization_code"), ("code", code), ("redirect_uri", redirectURI),
            ("client_id", clientId), ("code_verifier", codeVerifier),
        ])
    }

    public static func refreshRequest(refreshToken: String, clientId: String) -> URLRequest {
        formRequest([("grant_type", "refresh_token"), ("refresh_token", refreshToken), ("client_id", clientId)])
    }

    public struct Token: Codable, Sendable, Equatable {
        public let accessToken: String
        public let tokenType: String
        public let scope: [String]
        public let refreshToken: String?
        public let expiresAt: Date

        public init(accessToken: String, tokenType: String = "Bearer", scope: [String] = [], refreshToken: String?, expiresAt: Date) {
            self.accessToken = accessToken
            self.tokenType = tokenType
            self.scope = scope
            self.refreshToken = refreshToken
            self.expiresAt = expiresAt
        }

        /// Counts a token as expired a minute early, so no request starts with one about to lapse.
        public func isExpired(at now: Date = Date(), leeway: TimeInterval = 60) -> Bool {
            now.addingTimeInterval(leeway) >= expiresAt
        }
    }

    /// A refresh may come without a new refresh token; the old one then stays valid.
    public static func token(from data: Data, now: Date = Date(), previousRefreshToken: String? = nil) throws -> Token {
        struct Raw: Decodable {
            let access_token: String
            let token_type: String?
            let scope: String?
            let expires_in: Double
            let refresh_token: String?
        }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return Token(
            accessToken: raw.access_token,
            tokenType: raw.token_type ?? "Bearer",
            scope: (raw.scope ?? "").split(separator: " ").map(String.init),
            refreshToken: raw.refresh_token ?? previousRefreshToken,
            expiresAt: now.addingTimeInterval(raw.expires_in)
        )
    }

    // MARK: - Requests

    /// An API call without credentials; the client adds the bearer token.
    public struct Request: Sendable, Equatable {
        public let method: String
        public let url: URL
        public let body: Data?

        public init(method: String = "GET", url: URL, body: Data? = nil) {
            self.method = method
            self.url = url
            self.body = body
        }

        public func urlRequest(accessToken: String) -> URLRequest {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.httpMethod = method
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body {
                request.httpBody = body
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            } else if method != "GET" {
                // Spotify answers 411 to body-less PUT and POST without a length.
                request.setValue("0", forHTTPHeaderField: "Content-Length")
            }
            return request
        }
    }

    public enum SearchType: String, Sendable, CaseIterable {
        case album, artist, playlist, track
    }

    public static func savedAlbums(limit: Int = 50, offset: Int = 0) -> Request {
        get("me/albums", paging(limit, offset))
    }

    public static func savedTracks(limit: Int = 50, offset: Int = 0) -> Request {
        get("me/tracks", paging(limit, offset))
    }

    public static func myPlaylists(limit: Int = 50, offset: Int = 0) -> Request {
        get("me/playlists", paging(limit, offset))
    }

    /// Since February 2026 only for playlists the person owns or collaborates on.
    public static func playlistItems(playlistId: String, limit: Int = 50, offset: Int = 0) -> Request {
        get("playlists/\(playlistId)/items", paging(limit, offset) + [("additional_types", "track")])
    }

    public static func albumTracks(albumId: String, limit: Int = 50, offset: Int = 0) -> Request {
        get("albums/\(albumId)/tracks", paging(limit, offset))
    }

    public static func artistAlbums(artistId: String, includeGroups: [String] = ["album", "single"], limit: Int = 50, offset: Int = 0) -> Request {
        get("artists/\(artistId)/albums", [("include_groups", includeGroups.joined(separator: ","))] + paging(limit, offset))
    }

    /// Removed for Development Mode apps in February 2026; only apps with extended quota get an answer.
    public static func artistTopTracks(artistId: String) -> Request {
        get("artists/\(artistId)/top-tracks", [])
    }

    /// Followed artists page by cursor, not by offset.
    public static func followedArtists(limit: Int = 50, after: String? = nil) -> Request {
        get("me/following", [("type", "artist"), ("limit", String(clamp(limit)))] + (after.map { [("after", $0)] } ?? []))
    }

    public static func recentlyPlayed(limit: Int = 50, before: Date? = nil) -> Request {
        var query = [("limit", String(clamp(limit)))]
        if let before { query.append(("before", String(Int64(before.timeIntervalSince1970 * 1000)))) }
        return get("me/player/recently-played", query)
    }

    public static func search(_ query: String, types: [SearchType] = SearchType.allCases, limit: Int = maxSearchLimit, offset: Int = 0) -> Request {
        get("search", [
            ("q", query), ("type", types.map(\.rawValue).joined(separator: ",")),
            ("limit", String(min(max(limit, 1), maxSearchLimit))), ("offset", String(max(offset, 0))),
        ])
    }

    /// The page after this one, as the previous answer named it.
    public static func nextPage(_ url: URL) -> Request { Request(url: url) }

    // MARK: Playback

    public static func devices() -> Request { get("me/player/devices", []) }

    public static func playbackState() -> Request { get("me/player", [("additional_types", "track")]) }

    /// Where in a context playback starts.
    public enum PlayOffset: Sendable, Equatable {
        case position(Int)
        case uri(String)
    }

    /// Plays an album, playlist or artist (`contextURI`), or a list of tracks (`uris`); without either it resumes.
    public static func play(deviceId: String? = nil, contextURI: String? = nil, uris: [String]? = nil, offset: PlayOffset? = nil, positionMs: Int? = nil) -> Request {
        var body: [String: Any] = [:]
        if let contextURI { body["context_uri"] = contextURI }
        if let uris { body["uris"] = uris }
        switch offset {
        case .position(let index): body["offset"] = ["position": index]
        case .uri(let uri): body["offset"] = ["uri": uri]
        case nil: break
        }
        if let positionMs { body["position_ms"] = positionMs }
        return player("PUT", "play", device(deviceId), body: body.isEmpty ? nil : json(body))
    }

    public static func pause(deviceId: String? = nil) -> Request { player("PUT", "pause", device(deviceId)) }

    public static func next(deviceId: String? = nil) -> Request { player("POST", "next", device(deviceId)) }

    public static func previous(deviceId: String? = nil) -> Request { player("POST", "previous", device(deviceId)) }

    public static func seek(positionMs: Int, deviceId: String? = nil) -> Request {
        player("PUT", "seek", [("position_ms", String(max(positionMs, 0)))] + device(deviceId))
    }

    public static func volume(percent: Int, deviceId: String? = nil) -> Request {
        player("PUT", "volume", [("volume_percent", String(min(max(percent, 0), 100)))] + device(deviceId))
    }

    public static func shuffle(_ on: Bool, deviceId: String? = nil) -> Request {
        player("PUT", "shuffle", [("state", on ? "true" : "false")] + device(deviceId))
    }

    public static func repeatMode(_ mode: RepeatMode, deviceId: String? = nil) -> Request {
        let state = switch mode {
        case .one: "track"
        case .all: "context"
        case .off, .unknown: "off"
        }
        return player("PUT", "repeat", [("state", state)] + device(deviceId))
    }

    /// Moves playback to another device; `play` starts it there, otherwise the current state is kept.
    public static func transfer(to deviceId: String, play: Bool? = nil) -> Request {
        var body: [String: Any] = ["device_ids": [deviceId]]
        if let play { body["play"] = play }
        return Request(method: "PUT", url: url("me/player", []), body: json(body))
    }

    // MARK: - Response models

    public struct Image: Decodable, Sendable, Hashable {
        public let url: String
        public let width: Int?
        public let height: Int?
    }

    public struct ExternalURLs: Decodable, Sendable, Hashable {
        public let spotify: String?
    }

    public struct Artist: Decodable, Sendable, Hashable {
        public let id: String?
        public let name: String
        public let uri: String?
        public let images: [Image]?
        public let genres: [String]?
        public let externalUrls: ExternalURLs?

        enum CodingKeys: String, CodingKey { case id, name, uri, images, genres, externalUrls = "external_urls" }
    }

    public struct Album: Decodable, Sendable, Hashable {
        public let id: String?
        public let name: String
        public let uri: String?
        public let albumType: String?
        public let totalTracks: Int?
        public let releaseDate: String?
        public let images: [Image]?
        public let artists: [Artist]?
        public let genres: [String]?
        public let externalUrls: ExternalURLs?

        enum CodingKeys: String, CodingKey {
            case id, name, uri, albumType = "album_type", totalTracks = "total_tracks", releaseDate = "release_date"
            case images, artists, genres, externalUrls = "external_urls"
        }
    }

    public struct Track: Decodable, Sendable, Hashable {
        public let id: String?
        public let name: String
        public let uri: String?
        public let type: String?
        public let durationMs: Int?
        public let trackNumber: Int?
        public let discNumber: Int?
        public let isLocal: Bool?
        public let isPlayable: Bool?
        public let album: Album?
        public let artists: [Artist]?
        public let externalUrls: ExternalURLs?

        enum CodingKeys: String, CodingKey {
            case id, name, uri, type, durationMs = "duration_ms", trackNumber = "track_number", discNumber = "disc_number"
            case isLocal = "is_local", isPlayable = "is_playable", album, artists, externalUrls = "external_urls"
        }
    }

    public struct Playlist: Decodable, Sendable, Hashable {
        public struct Owner: Decodable, Sendable, Hashable {
            public let id: String?
            public let displayName: String?
            enum CodingKeys: String, CodingKey { case id, displayName = "display_name" }
        }

        public struct ItemCount: Decodable, Sendable, Hashable {
            public let total: Int?
        }

        public let id: String
        public let name: String
        public let uri: String
        public let description: String?
        public let collaborative: Bool?
        public let images: [Image]?
        public let owner: Owner?
        /// `items` since February 2026, `tracks` before.
        public let itemCount: Int?
        public let externalUrls: ExternalURLs?

        enum CodingKeys: String, CodingKey {
            case id, name, uri, description, collaborative, images, owner, items, tracks, externalUrls = "external_urls"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            uri = try c.decodeIfPresent(String.self, forKey: .uri) ?? "spotify:playlist:\(id)"
            description = (try? c.decodeIfPresent(String.self, forKey: .description)).flatMap { $0?.isEmpty == false ? $0 : nil }
            collaborative = try? c.decodeIfPresent(Bool.self, forKey: .collaborative)
            images = try? c.decodeIfPresent([Image].self, forKey: .images)
            owner = try? c.decodeIfPresent(Owner.self, forKey: .owner)
            let items = try? c.decodeIfPresent(ItemCount.self, forKey: .items)
            let tracks = try? c.decodeIfPresent(ItemCount.self, forKey: .tracks)
            itemCount = (items ?? nil)?.total ?? (tracks ?? nil)?.total
            externalUrls = try? c.decodeIfPresent(ExternalURLs.self, forKey: .externalUrls)
        }
    }

    public struct Device: Decodable, Sendable, Hashable, Identifiable {
        /// Restricted devices may come without an id and cannot be controlled.
        public let deviceId: String?
        public let name: String
        public let type: String
        public let isActive: Bool
        public let isPrivateSession: Bool
        public let isRestricted: Bool
        public let volumePercent: Int?
        public let supportsVolume: Bool

        public var id: String { deviceId ?? name }

        enum CodingKeys: String, CodingKey {
            case deviceId = "id", name, type, isActive = "is_active", isPrivateSession = "is_private_session"
            case isRestricted = "is_restricted", volumePercent = "volume_percent", supportsVolume = "supports_volume"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
            isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? false
            isPrivateSession = try c.decodeIfPresent(Bool.self, forKey: .isPrivateSession) ?? false
            isRestricted = try c.decodeIfPresent(Bool.self, forKey: .isRestricted) ?? false
            volumePercent = try? c.decodeIfPresent(Int.self, forKey: .volumePercent)
            supportsVolume = try c.decodeIfPresent(Bool.self, forKey: .supportsVolume) ?? true
        }
    }

    public struct Context: Decodable, Sendable, Hashable {
        public let type: String?
        public let uri: String?
    }

    /// What Spotify Connect is playing and where.
    public struct PlaybackState: Sendable, Hashable {
        public let device: Device?
        public let isPlaying: Bool
        public let progressMs: Int?
        public let shuffle: Bool
        public let repeatMode: RepeatMode
        public let context: Context?
        public let currentlyPlayingType: String?
        /// The track, when one plays; episodes and ads leave it empty.
        public let item: MediaItem?
        public let timestamp: Int64?

        public init(device: Device?, isPlaying: Bool, progressMs: Int?, shuffle: Bool, repeatMode: RepeatMode, context: Context?, currentlyPlayingType: String?, item: MediaItem?, timestamp: Int64?) {
            self.device = device
            self.isPlaying = isPlaying
            self.progressMs = progressMs
            self.shuffle = shuffle
            self.repeatMode = repeatMode
            self.context = context
            self.currentlyPlayingType = currentlyPlayingType
            self.item = item
            self.timestamp = timestamp
        }
    }

    /// A page of mapped items with the way to the next one.
    public struct Page: Sendable, Hashable {
        public let items: [MediaItem]
        public let total: Int?
        public let limit: Int?
        public let offset: Int?
        public let next: URL?
        /// For cursor paging: the value to pass as `after` (followed artists) or `before` (recently played).
        public let cursor: String?

        public var hasMore: Bool { next != nil }
    }

    public struct SearchResults: Sendable, Hashable {
        public let tracks: Page?
        public let albums: Page?
        public let artists: Page?
        public let playlists: Page?
    }

    // MARK: - Parsing

    public static func savedAlbums(from data: Data) throws -> Page {
        struct Saved: Decodable { let album: Album }
        return try page(data, of: Saved.self) { mediaItem($0.album) }
    }

    public static func savedTracks(from data: Data) throws -> Page {
        struct Saved: Decodable { let track: Track }
        return try page(data, of: Saved.self) { mediaItem($0.track) }
    }

    public static func playlists(from data: Data) throws -> Page {
        try page(data, of: Playlist.self) { mediaItem($0) }
    }

    /// Local files and episodes are left out; they cannot be played through the Web API as tracks.
    public static func playlistItems(from data: Data) throws -> Page {
        struct Entry: Decodable { let item: Track?; let track: Track? }
        return try page(data, of: Entry.self) { entry in
            guard let track = entry.item ?? entry.track, (track.type ?? "track") == "track", track.isLocal != true else { return nil }
            return mediaItem(track)
        }
    }

    /// Album tracks carry no album of their own; the caller passes the album they belong to.
    public static func albumTracks(from data: Data, album: MediaItem? = nil) throws -> Page {
        try page(data, of: Track.self) { mediaItem($0, album: album) }
    }

    public static func artistAlbums(from data: Data) throws -> Page {
        try page(data, of: Album.self) { mediaItem($0) }
    }

    public static func topTracks(from data: Data) throws -> [MediaItem] {
        struct Response: Decodable { let tracks: [Lossy<Track>] }
        return try JSONDecoder().decode(Response.self, from: data).tracks.compactMap { $0.value.flatMap { mediaItem($0) } }
    }

    public static func followedArtists(from data: Data) throws -> Page {
        struct Response: Decodable {
            struct Cursors: Decodable { let after: String? }
            struct Body: Decodable {
                let items: [Lossy<Artist>?]
                let total: Int?
                let limit: Int?
                let next: String?
                let cursors: Cursors?
            }
            let artists: Body
        }
        let body = try JSONDecoder().decode(Response.self, from: data).artists
        return Page(
            items: body.items.compactMap { $0?.value.flatMap { mediaItem($0) } }, total: body.total, limit: body.limit, offset: nil,
            next: body.next.flatMap(URL.init(string:)), cursor: body.cursors?.after
        )
    }

    public static func recentlyPlayed(from data: Data) throws -> Page {
        struct Response: Decodable {
            struct Cursors: Decodable { let before: String? }
            struct Played: Decodable { let track: Track }
            let items: [Lossy<Played>]
            let total: Int?
            let limit: Int?
            let next: String?
            let cursors: Cursors?
        }
        let body = try JSONDecoder().decode(Response.self, from: data)
        return Page(
            items: body.items.compactMap { $0.value.flatMap { mediaItem($0.track) } }, total: body.total, limit: body.limit, offset: nil,
            next: body.next.flatMap(URL.init(string:)), cursor: body.cursors?.before
        )
    }

    public static func searchResults(from data: Data) throws -> SearchResults {
        struct Response: Decodable {
            let tracks: Paging<Track>?
            let albums: Paging<Album>?
            let artists: Paging<Artist>?
            let playlists: Paging<Playlist>?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        return SearchResults(
            tracks: response.tracks?.page { mediaItem($0) },
            albums: response.albums?.page { mediaItem($0) },
            artists: response.artists?.page { mediaItem($0) },
            playlists: response.playlists?.page { mediaItem($0) }
        )
    }

    public static func devices(from data: Data) throws -> [Device] {
        struct Response: Decodable { let devices: [Lossy<Device>] }
        return try JSONDecoder().decode(Response.self, from: data).devices.compactMap(\.value)
    }

    /// Nil when nothing plays: Spotify then answers 204 with an empty body.
    public static func playbackState(from data: Data) throws -> PlaybackState? {
        guard !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) else { return nil }
        struct Raw: Decodable {
            let device: Device?
            let is_playing: Bool?
            let progress_ms: Int?
            let shuffle_state: Bool?
            let repeat_state: String?
            let context: Context?
            let currently_playing_type: String?
            let item: Lossy<Track>?
            let timestamp: Int64?
        }
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        let repeatMode: RepeatMode = switch raw.repeat_state {
        case "track": .one
        case "context": .all
        case "off", nil: .off
        default: .unknown
        }
        let track = raw.item?.value.flatMap { ($0.type ?? "track") == "track" ? $0 : nil }
        return PlaybackState(
            device: raw.device, isPlaying: raw.is_playing ?? false, progressMs: raw.progress_ms, shuffle: raw.shuffle_state ?? false,
            repeatMode: repeatMode, context: raw.context, currentlyPlayingType: raw.currently_playing_type,
            item: track.flatMap { mediaItem($0) }, timestamp: raw.timestamp
        )
    }

    // MARK: - Mapping

    /// The smallest picture at least 300 points wide, else the largest; Spotify lists them widest first.
    public static func bestImage(_ images: [Image]?) -> MediaImage? {
        guard let images, !images.isEmpty else { return nil }
        let sized = images.filter { $0.width != nil }
        let chosen = sized.filter { $0.width! >= 300 }.min { $0.width! < $1.width! }
            ?? sized.max { $0.width! < $1.width! }
            ?? images[0]
        return MediaImage(type: "thumb", path: chosen.url, provider: provider, remotelyAccessible: true)
    }

    public static func mediaItem(_ track: Track, album: MediaItem? = nil) -> MediaItem? {
        guard let id = track.id, track.isLocal != true else { return nil }
        let albumRef: ItemReference? = track.album.flatMap(reference) ?? album.map {
            ItemReference(itemId: $0.itemId, provider: provider, name: $0.name, uri: $0.uri, mediaType: .album, image: $0.thumb)
        }
        let image = bestImage(track.album?.images) ?? album?.thumb
        return MediaItem(
            itemId: id, provider: provider, name: track.name, uri: track.uri ?? "spotify:track:\(id)", mediaType: .track,
            images: image.map { [$0] } ?? [],
            artists: (track.artists ?? []).compactMap(reference),
            album: albumRef,
            duration: track.durationMs.map { Double($0) / 1000 },
            providerMappings: [mapping(id, track.externalUrls)],
            year: year(track.album?.releaseDate) ?? album?.year,
            trackNumber: track.trackNumber, discNumber: track.discNumber
        )
    }

    public static func mediaItem(_ album: Album) -> MediaItem? {
        guard let id = album.id else { return nil }
        return MediaItem(
            itemId: id, provider: provider, name: album.name, uri: album.uri ?? "spotify:album:\(id)", mediaType: .album,
            images: bestImage(album.images).map { [$0] } ?? [],
            artists: (album.artists ?? []).compactMap(reference),
            providerMappings: [mapping(id, album.externalUrls)],
            details: ItemDetails(genres: album.genres ?? [], releaseDate: album.releaseDate),
            year: year(album.releaseDate)
        )
    }

    public static func mediaItem(_ artist: Artist) -> MediaItem? {
        guard let id = artist.id else { return nil }
        return MediaItem(
            itemId: id, provider: provider, name: artist.name, uri: artist.uri ?? "spotify:artist:\(id)", mediaType: .artist,
            images: bestImage(artist.images).map { [$0] } ?? [],
            providerMappings: [mapping(id, artist.externalUrls)],
            details: ItemDetails(genres: artist.genres ?? [])
        )
    }

    /// The owner's name stands in the publisher field.
    public static func mediaItem(_ playlist: Playlist) -> MediaItem? {
        MediaItem(
            itemId: playlist.id, provider: provider, name: playlist.name, uri: playlist.uri, mediaType: .playlist,
            images: bestImage(playlist.images).map { [$0] } ?? [],
            providerMappings: [mapping(playlist.id, playlist.externalUrls)],
            publisher: playlist.owner?.displayName ?? playlist.owner?.id,
            details: ItemDetails(description: playlist.description)
        )
    }

    /// The Spotify id inside a `spotify:<type>:<id>` URI.
    public static func id(fromURI uri: String) -> String? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[0] == "spotify" else { return nil }
        return String(parts[2])
    }

    // MARK: - Errors

    /// Turns a status into the error the app reacts to; nil for success.
    public static func error(status: Int, data: Data, retryAfter: String?) -> SpotifyError? {
        switch status {
        case 200..<300: return nil
        case 401: return .unauthorized
        case 429: return .rateLimited(retryAfter: retryAfter.flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) })
        default:
            struct Body: Decodable {
                struct Detail: Decodable { let message: String?; let reason: String? }
                let error: Detail?
            }
            let detail = (try? JSONDecoder().decode(Body.self, from: data))?.error
            return .http(status: status, message: detail?.message, reason: detail?.reason)
        }
    }

    // MARK: - Helpers

    struct Paging<Element: Decodable>: Decodable {
        let items: [Lossy<Element>?]
        let total: Int?
        let limit: Int?
        let offset: Int?
        let next: String?

        func page(_ map: (Element) -> MediaItem?) -> Page {
            Page(
                items: items.compactMap { $0?.value.flatMap(map) }, total: total, limit: limit, offset: offset,
                next: next.flatMap(URL.init(string:)), cursor: nil
            )
        }
    }

    private static func page<Element: Decodable>(_ data: Data, of type: Element.Type, _ map: (Element) -> MediaItem?) throws -> Page {
        try JSONDecoder().decode(Paging<Element>.self, from: data).page(map)
    }

    private static func reference(_ artist: Artist) -> ItemReference? {
        guard let id = artist.id else { return nil }
        return ItemReference(itemId: id, provider: provider, name: artist.name, uri: artist.uri ?? "spotify:artist:\(id)", mediaType: .artist)
    }

    private static func reference(_ album: Album) -> ItemReference? {
        guard let id = album.id else { return nil }
        return ItemReference(itemId: id, provider: provider, name: album.name, uri: album.uri ?? "spotify:album:\(id)", mediaType: .album, image: bestImage(album.images))
    }

    private static func mapping(_ id: String, _ urls: ExternalURLs?) -> ProviderMapping {
        ProviderMapping(itemId: id, providerDomain: provider, providerInstance: provider, url: urls?.spotify)
    }

    private static func year(_ releaseDate: String?) -> Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }

    private static func clamp(_ limit: Int) -> Int { min(max(limit, 1), maxPageLimit) }

    private static func paging(_ limit: Int, _ offset: Int) -> [(String, String)] {
        [("limit", String(clamp(limit))), ("offset", String(max(offset, 0)))]
    }

    private static func device(_ id: String?) -> [(String, String)] {
        id.map { [("device_id", $0)] } ?? []
    }

    private static func url(_ path: String, _ query: [(String, String)]) -> URL {
        var components = URLComponents(url: apiBase.appending(path: path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
            // Keep "+" literal-safe: Spotify reads an unescaped "+" in q as a space.
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        return components.url!
    }

    private static func get(_ path: String, _ query: [(String, String)]) -> Request {
        Request(url: url(path, query))
    }

    private static func player(_ method: String, _ action: String, _ query: [(String, String)], body: Data? = nil) -> Request {
        Request(method: method, url: url("me/player/\(action)", query), body: body)
    }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    private static func formRequest(_ fields: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: accountsBase.appending(path: "api/token"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\(formEncode($0.0))=\(formEncode($0.1))" }.joined(separator: "&").utf8)
        return request
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// Errors from the Spotify Web API.
public enum SpotifyError: Error, Sendable, Equatable {
    /// The access token is missing, expired or revoked; refresh it or sign in again.
    case unauthorized
    /// Too many requests; wait the given seconds before the next one.
    case rateLimited(retryAfter: TimeInterval?)
    /// Any other failure, with Spotify's message and reason such as `NO_ACTIVE_DEVICE` or `PREMIUM_REQUIRED`.
    case http(status: Int, message: String?, reason: String?)
    case authorizationDenied(String)
    case stateMismatch
    case invalidResponse
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Runs Spotify requests with a bearer token the caller keeps fresh.
public struct SpotifyClient: Sendable {
    public typealias TokenProvider = @Sendable () async throws -> String
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let token: TokenProvider
    private let transport: Transport

    public init(token: @escaping TokenProvider, transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }) {
        self.token = token
        self.transport = transport
    }

    /// The raw answer body; throws `SpotifyError` for anything but success.
    public func send(_ request: Spotify.Request) async throws -> Data {
        let accessToken = try await token()
        let (data, response) = try await transport(request.urlRequest(accessToken: accessToken))
        guard let http = response as? HTTPURLResponse else { throw SpotifyError.invalidResponse }
        if let error = Spotify.error(status: http.statusCode, data: data, retryAfter: http.value(forHTTPHeaderField: "Retry-After")) {
            throw error
        }
        return data
    }

    public func savedAlbums(limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.savedAlbums(from: await send(Spotify.savedAlbums(limit: limit, offset: offset)))
    }

    public func savedTracks(limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.savedTracks(from: await send(Spotify.savedTracks(limit: limit, offset: offset)))
    }

    public func playlists(limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.playlists(from: await send(Spotify.myPlaylists(limit: limit, offset: offset)))
    }

    public func playlistItems(playlistId: String, limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.playlistItems(from: await send(Spotify.playlistItems(playlistId: playlistId, limit: limit, offset: offset)))
    }

    public func albumTracks(album: MediaItem, limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.albumTracks(from: await send(Spotify.albumTracks(albumId: album.itemId, limit: limit, offset: offset)), album: album)
    }

    public func artistAlbums(artistId: String, limit: Int = 50, offset: Int = 0) async throws -> Spotify.Page {
        try Spotify.artistAlbums(from: await send(Spotify.artistAlbums(artistId: artistId, limit: limit, offset: offset)))
    }

    public func artistTopTracks(artistId: String) async throws -> [MediaItem] {
        try Spotify.topTracks(from: await send(Spotify.artistTopTracks(artistId: artistId)))
    }

    public func followedArtists(limit: Int = 50, after: String? = nil) async throws -> Spotify.Page {
        try Spotify.followedArtists(from: await send(Spotify.followedArtists(limit: limit, after: after)))
    }

    public func recentlyPlayed(limit: Int = 50, before: Date? = nil) async throws -> Spotify.Page {
        try Spotify.recentlyPlayed(from: await send(Spotify.recentlyPlayed(limit: limit, before: before)))
    }

    public func search(_ query: String, types: [Spotify.SearchType] = Spotify.SearchType.allCases, limit: Int = Spotify.maxSearchLimit, offset: Int = 0) async throws -> Spotify.SearchResults {
        try Spotify.searchResults(from: await send(Spotify.search(query, types: types, limit: limit, offset: offset)))
    }

    public func devices() async throws -> [Spotify.Device] {
        try Spotify.devices(from: await send(Spotify.devices()))
    }

    public func playbackState() async throws -> Spotify.PlaybackState? {
        try Spotify.playbackState(from: await send(Spotify.playbackState()))
    }

    /// For the playback commands, which answer with an empty body.
    public func perform(_ request: Spotify.Request) async throws {
        _ = try await send(request)
    }
}
