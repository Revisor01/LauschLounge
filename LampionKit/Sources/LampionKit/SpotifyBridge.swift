import Foundation

/// The Spotify bridge: a Spotify Connect receiver on one's own server whose sound comes to the iPhone as a stream.
public struct SpotifyBridge: Sendable {
    public let base: URL
    public let key: String

    public init(base: URL, key: String) {
        self.base = base
        self.key = key
    }

    public struct Status: Decodable, Sendable, Equatable {
        public let deviceId: String
        public let deviceName: String
        public let stopped: Bool
        public let paused: Bool
        public let buffering: Bool
        public let contextUri: String?
        public let shuffleContext: Bool
        public let repeatContext: Bool
        public let repeatTrack: Bool
        public let track: Track?
    }

    public struct Track: Decodable, Sendable, Equatable {
        public let uri: String
        public let name: String
        public let artistNames: [String]
        public let artistUris: [String]?
        public let albumName: String
        public let albumUri: String?
        public let albumCoverUrl: String?
        /// Milliseconds; search results carry none.
        public let position: Int?
        public let duration: Int
        public var trackNumber: Int? = nil
        public var discNumber: Int? = nil
    }

    /// One page of the library: saved albums, playlists or followed artists.
    public struct Page: Sendable, Equatable {
        public let items: [MediaItem]
        public let offset: Int
        public let total: Int
        /// Entries the receiver sent, folders included, so the next page starts where this one ended.
        public let received: Int

        public var nextOffset: Int { offset + received }
        public var hasMore: Bool { received > 0 && nextOffset < total }
    }

    /// The tracks of an album, playlist, artist or the liked songs; the receiver gathers them first and says when it is done.
    public struct ContextTracks: Sendable, Equatable {
        public let tracks: [MediaItem]
        public let ready: Bool
    }

    public enum Library: String, Sendable {
        case albums, playlists, artists
    }

    public struct SearchResults: Sendable, Equatable {
        public var tracks: [MediaItem] = []
        public var albums: [MediaItem] = []
        public var artists: [MediaItem] = []
        public var playlists: [MediaItem] = []
    }

    /// The code to enter at spotify.com/pair while the receiver waits for an account.
    public struct PairingCode: Decodable, Sendable, Equatable {
        public let code: String
        public let url: String
    }

    public enum Command: Sendable, Equatable {
        /// A context such as an album or playlist, or a single track, optionally from one of its tracks.
        case play(uri: String, skipTo: String?, positionMs: Int)
        case pause, resume, next, previous
        case seek(positionMs: Int)
        case shuffle(Bool)
        case repeatContext(Bool)
        case repeatTrack(Bool)
        case addToQueue(uri: String)
    }

    /// The sound; the key travels in the address because players cannot add headers to every request.
    public var streamURL: URL {
        base.appending(path: "stream").appending(queryItems: [URLQueryItem(name: "token", value: key)])
    }

    // MARK: Requests

    public func statusRequest() -> URLRequest { call("status") }

    public func pairingCodeRequest() -> URLRequest { call("auth/code") }

    public func libraryRequest(_ library: Library, offset: Int = 0, limit: Int = 50) -> URLRequest {
        call("library/\(library.rawValue)", query: [URLQueryItem(name: "offset", value: String(offset)), URLQueryItem(name: "limit", value: String(limit))])
    }

    public func contextTracksRequest(uri: String) -> URLRequest {
        call("context/tracks", query: [URLQueryItem(name: "uri", value: uri)])
    }

    /// Search by kind: tracks, albums, artists or playlists.
    public func searchRequest(_ kind: String, query: String, limit: Int = 10) -> URLRequest {
        call("search/\(kind)", query: [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: String(limit))])
    }

    public func request(_ command: Command) -> URLRequest {
        switch command {
        case let .play(uri, skipTo, position):
            var body: [String: JSONValue] = ["uri": .string(uri)]
            if let skipTo { body["skip_to_uri"] = .string(skipTo) }
            if position > 0 { body["position"] = .number(Double(position)) }
            return call("player/play", body: body)
        case .pause: return call("player/pause", body: [:])
        case .resume: return call("player/resume", body: [:])
        case .next: return call("player/next", body: [:])
        case .previous: return call("player/prev", body: [:])
        case let .seek(position): return call("player/seek", body: ["position": .number(Double(max(0, position)))])
        case let .shuffle(on): return call("player/shuffle_context", body: ["shuffle_context": .bool(on)])
        case let .repeatContext(on): return call("player/repeat_context", body: ["repeat_context": .bool(on)])
        case let .repeatTrack(on): return call("player/repeat_track", body: ["repeat_track": .bool(on)])
        case let .addToQueue(uri): return call("player/add_to_queue", body: ["uri": .string(uri)])
        }
    }

    private func call(_ path: String, query: [URLQueryItem] = [], body: [String: JSONValue]? = nil) -> URLRequest {
        var url = base.appending(path: "api/" + path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            request.httpBody = try? encoder.encode(body)
        }
        return request
    }

    // MARK: Calls

    public func status(session: URLSession = .shared) async throws -> Status {
        try Self.decodeStatus(try await data(for: statusRequest(), session: session))
    }

    /// The code while the receiver waits for an account; nil once one is paired.
    public func pairingCode(session: URLSession = .shared) async throws -> PairingCode? {
        let (data, response) = try await session.data(for: pairingCodeRequest())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw SpotifyBridgeError.unauthorized }
        guard status == 200 else { return nil }
        return try? JSONDecoder().decode(PairingCode.self, from: data)
    }

    public func send(_ command: Command, session: URLSession = .shared) async throws {
        _ = try await data(for: request(command), session: session)
    }

    public func library(_ library: Library, offset: Int = 0, limit: Int = 50, session: URLSession = .shared) async throws -> Page {
        try Self.page(try await data(for: libraryRequest(library, offset: offset, limit: limit), session: session), library: library)
    }

    /// The four kinds at once; a kind that fails stays empty.
    public func search(_ query: String, limit: Int = 10, session: URLSession = .shared) async throws -> SearchResults {
        async let tracks = data(for: searchRequest("tracks", query: query, limit: limit), session: session)
        async let albums = try? data(for: searchRequest("albums", query: query, limit: limit), session: session)
        async let artists = try? data(for: searchRequest("artists", query: query, limit: limit), session: session)
        async let playlists = try? data(for: searchRequest("playlists", query: query, limit: limit), session: session)
        var results = SearchResults()
        results.tracks = try Self.searchTracks(try await tracks)
        if let data = await albums { results.albums = (try? Self.page(data, library: .albums).items) ?? [] }
        if let data = await artists { results.artists = (try? Self.page(data, library: .artists).items) ?? [] }
        if let data = await playlists { results.playlists = (try? Self.page(data, library: .playlists).items) ?? [] }
        return results
    }

    /// Asks until the receiver has gathered every track, a few seconds at most.
    public func tracks(of uri: String, session: URLSession = .shared) async throws -> [MediaItem] {
        var result = ContextTracks(tracks: [], ready: false)
        for attempt in 0..<12 {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(attempt < 4 ? 250 : 600)) }
            result = try Self.contextTracks(try await data(for: contextTracksRequest(uri: uri), session: session))
            if result.ready { break }
        }
        return result.tracks
    }

    private func data(for request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return data
        case 401: throw SpotifyBridgeError.unauthorized
        case 502: throw SpotifyBridgeError.receiverUnreachable
        default: throw SpotifyBridgeError.http(status: status, message: String(data: data, encoding: .utf8))
        }
    }

    // MARK: Mapping

    public static func decodeStatus(_ data: Data) throws -> Status {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Status.self, from: data)
    }

    public static func page(_ data: Data, library: Library) throws -> Page {
        struct Entry: Decodable {
            let uri: String
            let name: String
            let imageUrl: String?
            let artistNames: [String]?
            let year: Int?
            let description: String?
        }
        struct Response: Decodable {
            let items: [Lossy<Entry>]?
            let offset: Int?
            let total: Int?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(Response.self, from: data)
        let type: MediaType = switch library {
        case .albums: .album
        case .playlists: .playlist
        case .artists: .artist
        }
        let items = (response.items ?? []).compactMap(\.value).compactMap { entry -> MediaItem? in
            // Folders and local files carry no Spotify id and cannot be opened.
            guard let id = Spotify.id(fromURI: entry.uri), entry.uri.hasPrefix("spotify:\(type == .album ? "album" : type == .playlist ? "playlist" : "artist"):") else { return nil }
            return MediaItem(
                itemId: id, provider: Spotify.provider, name: entry.name, uri: entry.uri, mediaType: type,
                images: entry.imageUrl.map { [MediaImage(type: "thumb", path: $0, provider: Spotify.provider, remotelyAccessible: true)] } ?? [],
                artists: (entry.artistNames ?? []).map { ItemReference(itemId: $0, provider: Spotify.provider, name: $0, mediaType: .artist) },
                details: ItemDetails(description: entry.description.flatMap { $0.isEmpty ? nil : $0 }),
                year: entry.year
            )
        }
        let offset = response.offset ?? 0
        let received = response.items?.count ?? 0
        return Page(items: items, offset: offset, total: response.total ?? offset + received, received: received)
    }

    public static func searchTracks(_ data: Data) throws -> [MediaItem] {
        struct Response: Decodable { let items: [Lossy<Track>]? }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return (try decoder.decode(Response.self, from: data).items ?? []).compactMap(\.value).map(mediaItem)
    }

    public static func contextTracks(_ data: Data) throws -> ContextTracks {
        struct Entry: Decodable { let track: Track? }
        struct Response: Decodable {
            let ready: Bool?
            let tracks: [Lossy<Entry>]?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(Response.self, from: data)
        let tracks = (response.tracks ?? []).compactMap { $0.value?.track }.map(mediaItem)
        return ContextTracks(tracks: tracks, ready: response.ready ?? true)
    }

    public static func mediaItem(_ track: Track) -> MediaItem {
        let id = Spotify.id(fromURI: track.uri) ?? track.uri
        let artists = track.artistNames.enumerated().map { index, name in
            let uri = track.artistUris.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return ItemReference(itemId: uri.flatMap(Spotify.id(fromURI:)) ?? name, provider: Spotify.provider, name: name, uri: uri, mediaType: .artist)
        }
        let album = track.albumUri.flatMap { uri in
            uri.isEmpty ? nil : ItemReference(itemId: Spotify.id(fromURI: uri) ?? uri, provider: Spotify.provider, name: track.albumName, uri: uri, mediaType: .album)
        }
        let cover = track.albumCoverUrl.map { MediaImage(type: "thumb", path: $0, provider: Spotify.provider, remotelyAccessible: true) }
        return MediaItem(
            itemId: id, provider: Spotify.provider, name: track.name, uri: track.uri, mediaType: .track,
            images: cover.map { [$0] } ?? [],
            artists: artists,
            album: album,
            duration: Double(track.duration) / 1000,
            trackNumber: track.trackNumber, discNumber: track.discNumber
        )
    }

    /// The bridge's state in the form the app knows from Spotify Connect.
    public static func playbackState(_ status: Status) -> Spotify.PlaybackState? {
        guard !status.stopped, let track = status.track else { return nil }
        let repeatMode: RepeatMode = status.repeatTrack ? .one : (status.repeatContext ? .all : .off)
        return Spotify.PlaybackState(
            device: nil, isPlaying: !status.paused, progressMs: track.position, shuffle: status.shuffleContext,
            repeatMode: repeatMode, context: nil, currentlyPlayingType: "track", item: mediaItem(track), timestamp: nil
        )
    }
}

public enum SpotifyBridgeError: Error, Sendable, Equatable {
    /// The key does not fit the bridge.
    case unauthorized
    /// The bridge answers, the receiver behind it does not.
    case receiverUnreachable
    case http(status: Int, message: String?)
}
