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
        /// Milliseconds.
        public let position: Int
        public let duration: Int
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
    }

    /// The sound; the key travels in the address because players cannot add headers to every request.
    public var streamURL: URL {
        base.appending(path: "stream").appending(queryItems: [URLQueryItem(name: "token", value: key)])
    }

    // MARK: Requests

    public func statusRequest() -> URLRequest { call("status") }

    public func pairingCodeRequest() -> URLRequest { call("auth/code") }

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
        }
    }

    private func call(_ path: String, body: [String: JSONValue]? = nil) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "api/" + path), timeoutInterval: 10)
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
            duration: Double(track.duration) / 1000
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
