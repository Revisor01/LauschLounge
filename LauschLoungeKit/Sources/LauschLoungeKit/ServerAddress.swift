import Foundation

/// The address of a Music Assistant server and the URLs derived from it.
public struct ServerAddress: Codable, Sendable, Hashable {
    /// Base URL without trailing slash, for example `http://music.local:8095`.
    public let baseURL: URL

    /// Default port of the Music Assistant web server.
    public static let defaultPort = 8095

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    /// Parses what a person types: a host, host and port, or a full URL.
    public init?(userInput: String) {
        var text = userInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty else { return nil }
        components.scheme = scheme
        // A bare host means the default port; a URL with https or a path is taken as given (reverse proxy).
        if components.port == nil, scheme == "http", components.path.isEmpty || components.path == "/" {
            components.port = Self.defaultPort
        }
        while components.path.hasSuffix("/") { components.path.removeLast() }
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { return nil }
        self.baseURL = url
    }

    /// Whether the server answers here within the time; an address of the home network fails fast elsewhere.
    public func answers(within seconds: Double, session: URLSession = .shared) async -> Bool {
        var request = URLRequest(url: infoURL)
        request.timeoutInterval = seconds
        guard let (_, response) = try? await session.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    /// The first address that answers, tried in order; the last one when none does.
    public static func firstReachable(_ candidates: [ServerAddress], within seconds: Double = 3) async -> ServerAddress? {
        for candidate in candidates.dropLast() where await candidate.answers(within: seconds) {
            return candidate
        }
        return candidates.last
    }

    /// The WebSocket endpoint.
    public var webSocketURL: URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path += "/ws"
        return components.url!
    }

    /// The HTTP endpoint for single commands.
    public var apiURL: URL { baseURL.appending(path: "api") }

    /// The login endpoint.
    public var loginURL: URL { baseURL.appending(path: "auth/login") }

    /// The server info endpoint, reachable without login.
    public var infoURL: URL { baseURL.appending(path: "info") }

    /// Whether a URL points at this server, so the account token may go along; never to other hosts.
    public func owns(_ url: URL) -> Bool {
        url.scheme?.lowercased() == baseURL.scheme?.lowercased()
            && url.host()?.lowercased() == baseURL.host()?.lowercased()
            && (url.port ?? Self.defaultPort(url.scheme)) == (baseURL.port ?? Self.defaultPort(baseURL.scheme))
    }

    private static func defaultPort(_ scheme: String?) -> Int? {
        switch scheme?.lowercased() {
        case "http": 80
        case "https": 443
        default: nil
        }
    }

    /// Artwork through the server's own image proxy; third-party resizers are never used.
    public func imageURL(for image: MediaImage, size requested: Int = 0) -> URL? {
        let size = Self.proxySize(for: requested)
        if let proxyId = image.proxyId, !proxyId.isEmpty {
            var components = URLComponents(url: baseURL.appending(path: "imageproxy/\(proxyId)"), resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "size", value: String(size))]
            return components.url
        }
        if image.remotelyAccessible, size == 0, let url = URL(string: image.path), url.scheme?.hasPrefix("http") == true {
            return url
        }
        // The server unquotes the path twice, so it is quoted twice here.
        let once = image.path.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? image.path
        let twice = once.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? once
        let provider = image.provider.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? image.provider
        return URL(string: "\(baseURL.absoluteString)/imageproxy?path=\(twice)&provider=\(provider)&size=\(size)")
    }

    /// The server answers 400 for any size outside this list.
    public static let proxySizes = [80, 160, 256, 512, 1024]

    /// The smallest allowed size that covers the request; 0 keeps the original.
    public static func proxySize(for requested: Int) -> Int {
        guard requested > 0 else { return 0 }
        return proxySizes.first { $0 >= requested } ?? 1024
    }

    /// Resolves an image URL a player reports, which may be relative to the server.
    public func resolve(imageURLString string: String?) -> URL? {
        guard let string, !string.isEmpty else { return nil }
        if let url = URL(string: string), url.scheme != nil { return url }
        let path = string.hasPrefix("/") ? String(string.dropFirst()) : string
        return URL(string: "\(baseURL.absoluteString)/\(path)")
    }
}

extension CharacterSet {
    /// Characters left unescaped inside a query value.
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()
}
