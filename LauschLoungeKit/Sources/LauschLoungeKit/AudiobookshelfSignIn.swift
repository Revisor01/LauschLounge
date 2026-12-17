import Foundation

/// What opens an Audiobookshelf account: a key that lasts, or the tokens of a sign-in, which renew themselves.
public enum AudiobookshelfCredentials: Sendable, Equatable {
    case apiKey(String)
    case tokens(access: String, refresh: String)

    private struct Stored: Codable {
        let kind: String
        let access: String
        let refresh: String
    }

    /// Reads a keychain entry; entries from before the sign-in with a password hold the bare key.
    public init?(stored: String) {
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{"), let entry = try? JSONDecoder().decode(Stored.self, from: Data(trimmed.utf8)), entry.kind == "tokens" {
            self = .tokens(access: entry.access, refresh: entry.refresh)
        } else {
            self = .apiKey(trimmed)
        }
    }

    /// The keychain entry; a key stays bare, so entries written before still read the same.
    public var stored: String {
        switch self {
        case .apiKey(let key):
            return key
        case .tokens(let access, let refresh):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = (try? encoder.encode(Stored(kind: "tokens", access: access, refresh: refresh))) ?? Data()
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// What a request carries right now.
    public var bearer: String {
        switch self {
        case .apiKey(let key): key
        case .tokens(let access, _): access
        }
    }

    public var isAPIKey: Bool {
        if case .apiKey = self { true } else { false }
    }

    /// Whether the access token should be renewed before a use that takes `lasting` seconds.
    public func needsRenewal(now: Date, lasting: TimeInterval = 0) -> Bool {
        guard case .tokens(let access, _) = self, let claims = TokenClaims(access), let expires = claims.expires else { return false }
        let left = expires.timeIntervalSince(now)
        if left <= Self.leeway { return true }
        guard left < lasting else { return false }
        // A server handing out short tokens would otherwise be asked for a new one on every use.
        if let issued = claims.issued, now.timeIntervalSince(issued) < 60 { return false }
        return true
    }

    /// A token this close to its end may run out on the way to the server.
    static let leeway: TimeInterval = 30
}

/// The dates inside a token; the server alone checks its signature.
struct TokenClaims: Equatable {
    let expires: Date?
    let issued: Date?

    private struct Payload: Decodable {
        let exp: Double?
        let iat: Double?
    }

    init?(_ token: String) {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64), let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        expires = payload.exp.map(Date.init(timeIntervalSince1970:))
        issued = payload.iat.map(Date.init(timeIntervalSince1970:))
    }
}

public extension AudiobookshelfClient {
    /// What a sign-in with name and password gives; the password itself is not kept.
    struct SignIn: Sendable, Equatable {
        public let credentials: AudiobookshelfCredentials
        public let userName: String
    }

    /// Long enough for a book heard in one go or a queue of downloads.
    static let longUse: TimeInterval = 6 * 3600

    /// Without the header the server puts the refresh token into a cookie only.
    static func signInRequest(base: URL, user: String, password: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "/login"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")
        request.httpBody = try? JSONEncoder().encode(["username": user, "password": password])
        return request
    }

    static func renewRequest(base: URL, refresh: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "/auth/refresh"), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(refresh, forHTTPHeaderField: "x-refresh-token")
        return request
    }

    static func signOutRequest(base: URL, refresh: String) -> URLRequest {
        var request = URLRequest(url: base.appending(path: "/logout"), timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue(refresh, forHTTPHeaderField: "x-refresh-token")
        return request
    }

    /// Sign-in and renewal answer in the same shape; the older `token` field is deprecated and left alone.
    static func signIn(from data: Data) throws -> SignIn {
        struct Answer: Decodable {
            struct User: Decodable {
                let username: String?
                let accessToken: String?
                let refreshToken: String?
            }
            let user: User
        }
        guard let user = try? JSONDecoder().decode(Answer.self, from: data).user,
              let access = user.accessToken, !access.isEmpty, let refresh = user.refreshToken, !refresh.isEmpty else {
            throw MAError.unexpectedResponse
        }
        return SignIn(credentials: .tokens(access: access, refresh: refresh), userName: user.username ?? "")
    }

    /// Signs in with name and password; a wrong one throws `MAError.invalidCredentials`.
    static func signIn(base: URL, user: String, password: String, session: URLSession = .shared) async throws -> SignIn {
        let (data, response) = try await session.data(for: signInRequest(base: base, user: user, password: password))
        try check(response)
        return try signIn(from: data)
    }
}

/// The tokens of one sign-in; every request asks here, so requests running side by side renew only once.
public actor AudiobookshelfAuth {
    private let base: URL
    private let session: URLSession
    private let now: @Sendable () -> Date
    private let store: @Sendable (AudiobookshelfCredentials) -> Void
    private var credentials: AudiobookshelfCredentials
    private var renewing: Task<String, Error>?
    /// Once the server has refused to renew, only a new sign-in helps.
    private var ended = false

    /// `store` keeps renewed tokens, since the server takes each refresh token only once.
    public init(
        base: URL, credentials: AudiobookshelfCredentials, session: URLSession = .shared,
        now: @escaping @Sendable () -> Date = { .now }, store: @escaping @Sendable (AudiobookshelfCredentials) -> Void
    ) {
        self.base = base
        self.credentials = credentials
        self.session = session
        self.now = now
        self.store = store
    }

    /// A token good for the next `lasting` seconds, renewed first when it runs out before.
    public func token(lasting: TimeInterval = 0) async throws -> String {
        if ended { throw MAError.authenticationFailed }
        guard credentials.needsRenewal(now: now(), lasting: lasting) else { return credentials.bearer }
        return try await renewed()
    }

    /// The token after the server turned `rejected` down; another request may have renewed it already.
    public func token(replacing rejected: String) async throws -> String {
        if ended { throw MAError.authenticationFailed }
        guard credentials.bearer == rejected else { return credentials.bearer }
        return try await renewed()
    }

    /// Ends the session on the server, so the tokens left on the device open nothing.
    public func signOut() async {
        guard !ended else { return }
        ended = true
        // A renewal under way changes the refresh token the server knows the session by.
        _ = await renewing?.result
        guard case .tokens(_, let refresh) = credentials else { return }
        _ = try? await session.data(for: AudiobookshelfClient.signOutRequest(base: base, refresh: refresh))
    }

    private func renewed() async throws -> String {
        if let renewing { return try await renewing.value }
        guard case .tokens(_, let refresh) = credentials else { throw MAError.invalidCredentials }
        let task = Task { try await renew(with: refresh) }
        renewing = task
        return try await task.value
    }

    private func renew(with refresh: String) async throws -> String {
        defer { renewing = nil }
        let (data, response) = try await session.data(for: AudiobookshelfClient.renewRequest(base: base, refresh: refresh))
        do {
            try AudiobookshelfClient.check(response)
        } catch MAError.invalidCredentials {
            ended = true
            throw MAError.authenticationFailed
        }
        let fresh = try AudiobookshelfClient.signIn(from: data).credentials
        credentials = fresh
        // After signing out nothing may come back into the keychain.
        if !ended { store(fresh) }
        return fresh.bearer
    }
}
