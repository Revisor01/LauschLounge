import Foundation
import CryptoKit

/// What a listening service needs of a track; nil for anything without artist and title.
public struct ScrobbleTrack: Sendable, Equatable {
    public let artist: String
    public let title: String
    public let album: String?
    public let duration: Double?
    public let trackNumber: Int?

    public init?(_ item: MediaItem) {
        guard item.mediaType == .track, let artist = item.artists.first?.name, !artist.isEmpty, !item.name.isEmpty else { return nil }
        self.artist = artist
        title = item.name
        album = item.album?.name.isEmpty == false ? item.album?.name : nil
        duration = item.duration
        trackNumber = item.trackNumber
    }
}

/// ListenBrainz: listens go in with the user's own token from their profile page.
public enum ListenBrainz {
    public static let base = URL(string: "https://api.listenbrainz.org")!

    /// A listen once it counts, or the track playing now when no time is given.
    public static func submitRequest(token: String, track: ScrobbleTrack, listenedAt: Date?, base: URL = base) -> URLRequest {
        var info: [String: Any] = ["submission_client": "Lausch Lounge", "media_player": "Lausch Lounge"]
        if let duration = track.duration { info["duration_ms"] = Int(duration * 1000) }
        if let number = track.trackNumber { info["tracknumber"] = number }
        var metadata: [String: Any] = ["artist_name": track.artist, "track_name": track.title, "additional_info": info]
        if let album = track.album { metadata["release_name"] = album }
        var listen: [String: Any] = ["track_metadata": metadata]
        if let listenedAt { listen["listened_at"] = Int(listenedAt.timeIntervalSince1970) }
        let body: [String: Any] = ["listen_type": listenedAt == nil ? "playing_now" : "single", "payload": [listen]]
        var request = URLRequest(url: base.appending(path: "1/submit-listens"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return request
    }

    public static func validateRequest(token: String, base: URL = base) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "1/validate-token"), timeoutInterval: 20)
        request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// The account name for a valid token; a token the service does not know is the credentials error.
    public static func userName(from data: Data) throws -> String {
        struct Answer: Decodable { let valid: Bool?; let user_name: String? }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard answer.valid == true, let name = answer.user_name else { throw MAError.invalidCredentials }
        return name
    }
}

/// Last.fm: calls are signed with the app's secret; the listener signs in once and the session key is kept.
public enum LastFM {
    public static let endpoint = URL(string: "https://ws.audioscrobbler.com/2.0/")!

    /// The md5 of every parameter name and value in name order, then the secret; format stays out.
    static func signature(_ parameters: [String: String], secret: String) -> String {
        let text = parameters.filter { $0.key != "format" }.sorted { $0.key < $1.key }.map { $0.key + $0.value }.joined() + secret
        return Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func signedRequest(_ parameters: [String: String], key: String, secret: String, endpoint: URL = endpoint) -> URLRequest {
        var all = parameters
        all["api_key"] = key
        all["api_sig"] = signature(all, secret: secret)
        all["format"] = "json"
        var form = URLComponents()
        form.queryItems = all.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        // A plus would arrive as a space.
        request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return request
    }

    public static func sessionRequest(user: String, password: String, key: String, secret: String) -> URLRequest {
        signedRequest(["method": "auth.getMobileSession", "username": user, "password": password], key: key, secret: secret)
    }

    public static func scrobbleRequest(track: ScrobbleTrack, at date: Date, key: String, secret: String, session: String) -> URLRequest {
        var parameters = trackParameters(track)
        parameters["method"] = "track.scrobble"
        parameters["timestamp"] = String(Int(date.timeIntervalSince1970))
        parameters["sk"] = session
        return signedRequest(parameters, key: key, secret: secret)
    }

    public static func nowPlayingRequest(track: ScrobbleTrack, key: String, secret: String, session: String) -> URLRequest {
        var parameters = trackParameters(track)
        parameters["method"] = "track.updateNowPlaying"
        parameters["sk"] = session
        return signedRequest(parameters, key: key, secret: secret)
    }

    private static func trackParameters(_ track: ScrobbleTrack) -> [String: String] {
        var parameters = ["artist": track.artist, "track": track.title]
        if let album = track.album { parameters["album"] = album }
        if let duration = track.duration { parameters["duration"] = String(Int(duration.rounded())) }
        if let number = track.trackNumber { parameters["trackNumber"] = String(number) }
        return parameters
    }

    /// The session key and account name after signing in.
    public static func session(from data: Data) throws -> (key: String, name: String) {
        try check(data)
        struct Answer: Decodable { struct Session: Decodable { let name: String; let key: String }; let session: Session }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return (answer.session.key, answer.session.name)
    }

    /// Last.fm answers errors with status 200 or 403 and a number in the body.
    public static func check(_ data: Data) throws {
        struct Failure: Decodable { let error: Int; let message: String? }
        guard let failure = try? JSONDecoder().decode(Failure.self, from: data) else { return }
        // 4 is a wrong login, 9 a session the listener revoked.
        if failure.error == 4 || failure.error == 9 { throw MAError.invalidCredentials }
        throw MAError.server(code: failure.error, details: failure.message ?? "")
    }
}
