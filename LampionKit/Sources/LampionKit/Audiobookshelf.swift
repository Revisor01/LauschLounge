import Foundation

/// Direct access to an Audiobookshelf server, for loading books onto the device; the music server only streams them.
public struct AudiobookshelfClient: Sendable {
    public let base: URL
    let key: String
    let session: URLSession
    /// Set after a sign-in with a password; its tokens run out and are renewed, a key is not.
    let auth: AudiobookshelfAuth?

    public init(base: URL, key: String, session: URLSession = .shared) {
        self.base = base
        self.key = key
        self.session = session
        auth = nil
    }

    public init(base: URL, auth: AudiobookshelfAuth, session: URLSession = .shared) {
        self.base = base
        key = ""
        self.session = session
        self.auth = auth
    }

    /// A client whose token is good for `lasting` seconds, for addresses and requests that leave this client's hands.
    public func authorized(lasting: TimeInterval = 0) async throws -> AudiobookshelfClient {
        guard let auth else { return self }
        return AudiobookshelfClient(base: base, key: try await auth.token(lasting: lasting), session: session)
    }

    /// Sends with a valid token; one the server turns down is renewed once and the request repeated.
    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard let auth else { return try await session.data(for: request) }
        var request = request
        let token = try await auth.token()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let answer = try await session.data(for: request)
        guard (answer.1 as? HTTPURLResponse)?.statusCode == 401 else { return answer }
        request.setValue("Bearer \(try await auth.token(replacing: token))", forHTTPHeaderField: "Authorization")
        return try await session.data(for: request)
    }

    /// One audio file of a book.
    public struct AudioFile: Codable, Sendable, Equatable {
        public let ino: String
        public let index: Int
        public let mimeType: String?
        public let duration: Double?
        public let ext: String
        public let size: Int64
        /// Where the server keeps the file, for servers that do not find it by its id.
        public let url: String?

        init(ino: String, index: Int, mimeType: String?, duration: Double?, ext: String, size: Int64, url: String? = nil) {
            self.ino = ino
            self.index = index
            self.mimeType = mimeType
            self.duration = duration
            self.ext = ext
            self.size = size
            self.url = url
        }

        enum CodingKeys: String, CodingKey { case ino, index, mimeType, duration, metadata, url }
        enum MetadataKeys: String, CodingKey { case ext, size }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ino = try c.decode(String.self, forKey: .ino)
            index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
            mimeType = try c.decodeIfPresent(String.self, forKey: .mimeType)
            duration = try c.decodeIfPresent(Double.self, forKey: .duration)
            let m = try c.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata)
            ext = (try m.decodeIfPresent(String.self, forKey: .ext) ?? "").trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            size = try m.decodeIfPresent(Int64.self, forKey: .size) ?? 0
            url = try c.decodeIfPresent(String.self, forKey: .url)
        }

        /// Written in the server's own shape, so a stored file reads back through the same decoder.
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(ino, forKey: .ino)
            try c.encode(index, forKey: .index)
            try c.encodeIfPresent(mimeType, forKey: .mimeType)
            try c.encodeIfPresent(duration, forKey: .duration)
            var m = c.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata)
            try m.encode(ext, forKey: .ext)
            try m.encode(size, forKey: .size)
            try c.encodeIfPresent(url, forKey: .url)
        }
    }

    private struct Item: Decodable {
        struct Media: Decodable { let audioFiles: [AudioFile]? }
        let media: Media
    }

    /// The audio files of a book in playing order.
    public static func audioFiles(from data: Data) throws -> [AudioFile] {
        try JSONDecoder().decode(Item.self, from: data).media.audioFiles?.sorted { $0.index < $1.index } ?? []
    }

    public func audioFiles(of itemId: String) async throws -> [AudioFile] {
        let (data, response) = try await send(request(path: "/api/items/\(itemId)"))
        try Self.check(response)
        return try Self.audioFiles(from: data)
    }

    /// Whether address and key work.
    public func verify() async throws {
        _ = try await userName()
    }

    /// The name of the account the key belongs to.
    public func userName() async throws -> String {
        let (data, response) = try await send(request(path: "/api/me"))
        try Self.check(response)
        return try Self.userName(from: data)
    }

    static func userName(from data: Data) throws -> String {
        struct Me: Decodable { let username: String }
        return try JSONDecoder().decode(Me.self, from: data).username
    }

    /// The request for one file, signed with the key; it suits a background download. After a sign-in with a password, ask `authorized` first.
    public func downloadRequest(itemId: String, file: AudioFile) -> URLRequest {
        request(path: "/api/items/\(itemId)/file/\(file.ino)/download", timeout: 120)
    }

    func request(path: String, timeout: TimeInterval = 20) -> URLRequest {
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: timeout)
        if !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    static func check(_ response: URLResponse) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
    }
}

public extension MediaItem {
    /// The book's id at Audiobookshelf, when it comes from there.
    var audiobookshelfId: String? {
        guard mediaType == .audiobook else { return nil }
        return providerMappings.first { $0.providerDomain == "audiobookshelf" }?.itemId
    }

    /// The Audiobookshelf server a cover points to; the music server passes those addresses through unchanged.
    var audiobookshelfServer: URL? {
        for image in images where image.provider.hasPrefix("audiobookshelf") {
            guard let url = URL(string: image.path), let scheme = url.scheme, scheme.hasPrefix("http"), let host = url.host() else { continue }
            var parts = URLComponents()
            parts.scheme = scheme
            parts.host = host
            parts.port = url.port
            return parts.url
        }
        return nil
    }
}
