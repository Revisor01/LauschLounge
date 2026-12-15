import Foundation

/// Signing in with plex.tv and loading tracks straight from a Plex server; the music server only streams them.
public enum Plex {
    public static let product = "Lausch Lounge"

    /// The headers plex.tv expects from every app; the identifier stays the same for this installation.
    public static func headers(clientId: String, token: String? = nil) -> [String: String] {
        var headers = [
            "Accept": "application/json",
            "X-Plex-Product": product,
            "X-Plex-Client-Identifier": clientId,
            "X-Plex-Platform": "iOS",
        ]
        if let token { headers["X-Plex-Token"] = token }
        return headers
    }

    /// A code the person confirms at plex.tv; the app then asks for it until a token comes back.
    public struct Pin: Decodable, Sendable, Equatable {
        public let id: Int
        public let code: String
        public let authToken: String?
    }

    /// The sign-in page for a code, opened in the browser.
    public static func signInURL(code: String, clientId: String) -> URL {
        var parts = URLComponents(string: "https://app.plex.tv/auth")!
        var fragment = URLComponents()
        fragment.queryItems = [
            URLQueryItem(name: "clientID", value: clientId),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "context[device][product]", value: product),
        ]
        parts.fragment = "?" + (fragment.percentEncodedQuery ?? "")
        return parts.url!
    }

    /// A plex.tv account, the main one or a managed user of a Plex Home.
    public struct User: Decodable, Sendable, Equatable {
        public let id: Int
        public let uuid: String
        public let title: String
        public let friendlyName: String?
        public let restricted: Bool?

        /// What Plex itself shows: the chosen name, else the account title.
        public var name: String { friendlyName.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    }

    public static func user(from data: Data) throws -> User {
        try JSONDecoder().decode(User.self, from: data)
    }

    /// A member of the owner's Plex Home; restricted ones are the managed accounts, such as for children.
    public struct HomeUser: Decodable, Sendable, Equatable, Identifiable {
        public let id: Int
        public let uuid: String
        public let title: String
        public let friendlyName: String?
        public let restricted: Bool
        /// Switching to it needs its PIN.
        public let protected: Bool
        public let admin: Bool

        public var name: String { friendlyName.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    }

    /// Restricted members first, the rest by name.
    public static func homeUsers(from data: Data) throws -> [HomeUser] {
        struct Home: Decodable { let users: [HomeUser] }
        return try JSONDecoder().decode(Home.self, from: data).users.sorted {
            $0.restricted != $1.restricted ? $0.restricted : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// The token of the member switched to.
    public static func switchedToken(from data: Data) throws -> String {
        struct Answer: Decodable { let authToken: String? }
        guard let token = try JSONDecoder().decode(Answer.self, from: data).authToken, !token.isEmpty else { throw MAError.unexpectedResponse }
        return token
    }

    /// A media server of the account with the ways to reach it.
    public struct Server: Decodable, Sendable, Equatable, Identifiable {
        public struct Connection: Decodable, Sendable, Equatable {
            public let uri: String
            public let local: Bool
            public let relay: Bool

            enum CodingKeys: String, CodingKey { case uri, local, relay }

            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                uri = try c.decode(String.self, forKey: .uri)
                local = try c.decodeIfPresent(Bool.self, forKey: .local) ?? false
                relay = try c.decodeIfPresent(Bool.self, forKey: .relay) ?? false
            }
        }

        public let name: String
        public let clientIdentifier: String
        public let accessToken: String?
        public let owned: Bool
        public let provides: String
        public let connections: [Connection]

        public var id: String { clientIdentifier }

        enum CodingKeys: String, CodingKey { case name, clientIdentifier, accessToken, owned, provides, connections }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            clientIdentifier = try c.decode(String.self, forKey: .clientIdentifier)
            accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
            owned = try c.decodeIfPresent(Bool.self, forKey: .owned) ?? false
            provides = try c.decodeIfPresent(String.self, forKey: .provides) ?? ""
            connections = try c.decodeIfPresent([Connection].self, forKey: .connections) ?? []
        }

        /// Home network first, then direct remote, the slow relay last.
        public var addressesToTry: [URL] {
            let ordered = connections.filter { $0.local && !$0.relay } + connections.filter { !$0.local && !$0.relay } + connections.filter(\.relay)
            return ordered.compactMap { URL(string: $0.uri) }
        }
    }

    /// The account's servers, the own ones first.
    public static func servers(from data: Data) throws -> [Server] {
        try JSONDecoder().decode([Server].self, from: data)
            .filter { $0.provides.split(separator: ",").contains("server") }
            .sorted { $0.owned && !$1.owned }
    }

    /// The file of a track as Plex stores it.
    public struct Part: Sendable, Equatable {
        public let key: String
        public let size: Int64?
        public let format: String
    }

    /// The first file of a track's metadata.
    public static func part(from data: Data) throws -> Part {
        struct Response: Decodable {
            struct Container: Decodable { let Metadata: [Item]? }
            struct Item: Decodable { let Media: [Media]? }
            struct Media: Decodable { let Part: [RawPart]? }
            struct RawPart: Decodable { let key: String; let size: Int64?; let container: String? }
            let MediaContainer: Container
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let raw = response.MediaContainer.Metadata?.first?.Media?.first?.Part?.first else { throw MAError.unexpectedResponse }
        let ext = URL(string: raw.key)?.pathExtension.lowercased() ?? ""
        return Part(key: raw.key, size: raw.size, format: ext.isEmpty ? (raw.container == "mp4" ? "m4a" : raw.container ?? "mp3") : ext)
    }

    /// The server's own identifier from /identity, in JSON or the older XML.
    public static func machineIdentifier(from data: Data) -> String? {
        struct Answer: Decodable {
            struct Container: Decodable { let machineIdentifier: String? }
            let MediaContainer: Container
        }
        if let id = try? JSONDecoder().decode(Answer.self, from: data).MediaContainer.machineIdentifier {
            return id.isEmpty ? nil : id
        }
        guard let text = String(data: data, encoding: .utf8), let match = text.firstMatch(of: /machineIdentifier="([^"]+)"/) else { return nil }
        return String(match.1)
    }

    /// A certificate vouches for the host; over plain http any device in a foreign network could take the token.
    public static func sendsTokenUnchecked(_ base: URL) -> Bool {
        base.scheme?.lowercased() == "https"
    }

    /// Whether an address may get the token: it must name the chosen server, or be https where no server was kept.
    public static func trusts(_ base: URL, answered: String?, expected: String?) -> Bool {
        guard let answered else { return false }
        if let expected { return answered == expected }
        return sendsTokenUnchecked(base)
    }
}

/// Talks to plex.tv for the sign-in and the list of servers.
public struct PlexAccount: Sendable {
    public let clientId: String
    private let session: URLSession

    public init(clientId: String, session: URLSession = .shared) {
        self.clientId = clientId
        self.session = session
    }

    public func createPin() async throws -> Plex.Pin {
        var request = URLRequest(url: URL(string: "https://plex.tv/api/v2/pins?strong=true")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        Plex.headers(clientId: clientId).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try JSONDecoder().decode(Plex.Pin.self, from: try await load(request))
    }

    /// The token once the person confirmed the code, nil while they have not.
    public func token(for pin: Plex.Pin) async throws -> String? {
        var request = URLRequest(url: URL(string: "https://plex.tv/api/v2/pins/\(pin.id)")!, timeoutInterval: 15)
        Plex.headers(clientId: clientId).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let token = try JSONDecoder().decode(Plex.Pin.self, from: try await load(request)).authToken
        return token?.isEmpty == false ? token : nil
    }

    public func servers(token: String) async throws -> [Plex.Server] {
        var request = URLRequest(url: URL(string: "https://clients.plex.tv/api/v2/resources?includeHttps=1&includeRelay=1")!, timeoutInterval: 20)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try Plex.servers(from: try await load(request))
    }

    public func homeUsers(token: String) async throws -> [Plex.HomeUser] {
        var request = URLRequest(url: URL(string: "https://plex.tv/api/v2/home/users")!, timeoutInterval: 15)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try Plex.homeUsers(from: try await load(request))
    }

    /// Signs in as a member of the owner's Plex Home; a managed account has no password of its own.
    public func switchRequest(uuid: String, pin: String?, token: String) throws -> URLRequest {
        // The identifier comes from plex.tv and lands in the path, so only letters, digits and dashes.
        guard !uuid.isEmpty, uuid.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
              var parts = URLComponents(string: "https://plex.tv/api/v2/home/users/\(uuid)/switch") else { throw MAError.unexpectedResponse }
        if let pin, !pin.isEmpty { parts.queryItems = [URLQueryItem(name: "pin", value: pin)] }
        guard let url = parts.url else { throw MAError.unexpectedResponse }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return request
    }

    /// The member's own token; a wrong PIN is the credentials error.
    public func switchUser(uuid: String, pin: String?, token: String) async throws -> String {
        try Plex.switchedToken(from: try await load(try switchRequest(uuid: uuid, pin: pin, token: token)))
    }

    /// The account a token belongs to.
    public func user(token: String) async throws -> Plex.User {
        var request = URLRequest(url: URL(string: "https://plex.tv/api/v2/user")!, timeoutInterval: 15)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return try Plex.user(from: try await load(request))
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return data
    }
}

/// One Plex media server, reached at one address.
public struct PlexServerClient: Sendable {
    public let base: URL
    private let token: String
    private let clientId: String
    private let session: URLSession

    public init(base: URL, token: String, clientId: String, session: URLSession = .shared) {
        self.base = base
        self.token = token
        self.clientId = clientId
        self.session = session
    }

    /// Asks the address who answers there; without the token, because it may be another device in a foreign network.
    public var identityRequest: URLRequest {
        var request = URLRequest(url: base.appending(path: "/identity"), timeoutInterval: 4)
        Plex.headers(clientId: clientId).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return request
    }

    /// Whether the chosen server answers at this address; a short wait, because several addresses are tried in turn.
    public func reachable(machineIdentifier expected: String?) async -> Bool {
        guard let (data, response) = try? await session.data(for: identityRequest),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return Plex.trusts(base, answered: Plex.machineIdentifier(from: data), expected: expected)
    }

    public func part(ratingKey: String) async throws -> Plex.Part {
        var request = URLRequest(url: base.appending(path: "/library/metadata/\(ratingKey)"), timeoutInterval: 20)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw MAError.invalidCredentials }
        guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
        return try Plex.part(from: data)
    }

    /// The original file, not a transcode; signed with the token for a background download.
    public func downloadRequest(_ part: Plex.Part) -> URLRequest {
        var parts = URLComponents(url: base.appending(path: part.key), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "download", value: "1")]
        var request = URLRequest(url: parts.url!, timeoutInterval: 120)
        Plex.headers(clientId: clientId, token: token).forEach { request.setValue($1, forHTTPHeaderField: $0) }
        return request
    }
}

public extension MediaItem {
    /// The track's key at Plex, when it comes from there.
    var plexRatingKey: String? {
        guard mediaType == .track,
              let id = providerMappings.first(where: { $0.providerDomain == "plex" })?.itemId else { return nil }
        return id.split(separator: "/").last.map(String.init)
    }

    /// The Plex server a track belongs to, as its web address names it.
    var plexServerId: String? {
        guard let url = providerMappings.first(where: { $0.providerDomain == "plex" })?.url,
              let range = url.range(of: "/server/") else { return nil }
        let rest = url[range.upperBound...]
        return rest.split(separator: "/").first.map(String.init)
    }
}
