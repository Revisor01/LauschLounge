import Foundation
import Testing
@testable import LauschLoungeKit

/// Ein Token in der Form des Servers; die Signatur prüft nur der Server.
private func jwt(type: String = "access", issued: Date? = nil, expires: Date?, mark: String = "a") -> String {
    var claims: [String: Any] = ["userId": "u1", "username": "hoerer", "jti": mark, "type": type]
    if let issued { claims["iat"] = Int(issued.timeIntervalSince1970) }
    if let expires { claims["exp"] = Int(expires.timeIntervalSince1970) }
    func part(_ object: [String: Any]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    return [part(["alg": "HS256", "typ": "JWT"]), part(claims), "sig"].joined(separator: ".")
}

/// Antwort von POST /login und POST /auth/refresh, Form am 15.12.2026 gegen Audiobookshelf 2.39.0 gemessen, auf die gelesenen Felder gekürzt.
private func answer(access: String, refresh: String?) -> Data {
    var user: [String: Any] = ["id": "u1", "username": "hoerer", "token": "alt", "isOldToken": false, "accessToken": access]
    user["refreshToken"] = refresh ?? NSNull()
    return try! JSONSerialization.data(withJSONObject: ["user": user, "userDefaultLibraryId": "lib", "Source": "docker"])
}

/// Steht für den Server: beantwortet Anfragen je Host aus einer Funktion und zählt sie.
final class ServerStub: URLProtocol {
    typealias Handler = @Sendable (URLRequest) -> (status: Int, body: Data)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    nonisolated(unsafe) private static var seen: [String: [URLRequest]] = [:]
    nonisolated(unsafe) private static var slow: [String: String] = [:]

    /// Jeder Test bekommt einen eigenen Host, damit parallele Tests sich nicht in die Quere kommen.
    static func server(slow path: String? = nil, _ handler: @escaping Handler) -> (base: URL, session: URLSession) {
        let host = "abs-\(UUID().uuidString.lowercased()).example"
        lock.withLock {
            handlers[host] = handler
            slow[host] = path
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ServerStub.self]
        return (URL(string: "https://\(host)")!, URLSession(configuration: configuration))
    }

    static func requests(to base: URL, path: String) -> [URLRequest] {
        lock.withLock { seen[base.host() ?? ""] ?? [] }.filter { $0.url?.path == path }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url?.host() ?? ""
        let (handler, slow) = Self.lock.withLock {
            Self.seen[host, default: []].append(request)
            return (Self.handlers[host], Self.slow[host])
        }
        let result = handler?(request) ?? (status: 500, body: Data())
        // Die Pause lässt gleichzeitige Anfragen wirklich gleichzeitig unterwegs sein.
        let pause = request.url?.path == slow ? 0.6 : 0.05
        nonisolated(unsafe) let load = self
        DispatchQueue.global().asyncAfter(deadline: .now() + pause) {
            let response = HTTPURLResponse(url: load.request.url!, statusCode: result.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            load.client?.urlProtocol(load, didReceive: response, cacheStoragePolicy: .notAllowed)
            load.client?.urlProtocol(load, didLoad: result.body)
            load.client?.urlProtocolDidFinishLoading(load)
        }
    }
}

/// Merkt sich, was in den Schlüsselbund ginge.
private final class Kept: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AudiobookshelfCredentials] = []
    var all: [AudiobookshelfCredentials] { lock.withLock { values } }
    func keep(_ value: AudiobookshelfCredentials) { lock.withLock { values.append(value) } }
}

@Suite("Audiobookshelf-Anmeldung")
struct AudiobookshelfSignInTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func bearer(_ request: URLRequest) -> String? {
        request.value(forHTTPHeaderField: "Authorization").map { String($0.dropFirst("Bearer ".count)) }
    }

    // MARK: Antwort und Ablage

    @Test func signInAnswerGivesTokensAndName() throws {
        let access = jwt(expires: now.addingTimeInterval(3600))
        let refresh = jwt(type: "refresh", expires: now.addingTimeInterval(86_400))
        let signIn = try AudiobookshelfClient.signIn(from: answer(access: access, refresh: refresh))
        #expect(signIn.credentials == .tokens(access: access, refresh: refresh))
        #expect(signIn.userName == "hoerer")
    }

    @Test func answerWithoutRefreshTokenIsRejected() {
        // Ohne den Kopf x-return-tokens steht der Refresh-Token nur im Cookie; damit ließe sich nichts erneuern.
        #expect(throws: MAError.unexpectedResponse) {
            try AudiobookshelfClient.signIn(from: answer(access: jwt(expires: now), refresh: nil))
        }
        #expect(throws: MAError.unexpectedResponse) { try AudiobookshelfClient.signIn(from: Data(#"{"user":{"username":"x"}}"#.utf8)) }
    }

    @Test func signInRequestAsksForTokens() throws {
        let request = AudiobookshelfClient.signInRequest(base: URL(string: "https://abs.example/buecher")!, user: "hoerer", password: "geheim \"1\"")
        #expect(request.url?.absoluteString == "https://abs.example/buecher/login")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-return-tokens") == "true")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.httpBody))
        #expect(body == ["username": "hoerer", "password": "geheim \"1\""])
    }

    @Test func renewRequestCarriesOnlyTheRefreshToken() {
        let request = AudiobookshelfClient.renewRequest(base: URL(string: "https://abs.example")!, refresh: "r1")
        #expect(request.url?.absoluteString == "https://abs.example/auth/refresh")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-refresh-token") == "r1")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func aBareKeychainEntryIsAnAPIKey() {
        #expect(AudiobookshelfCredentials(stored: " alter-schluessel\n") == .apiKey("alter-schluessel"))
        #expect(AudiobookshelfCredentials.apiKey("alter-schluessel").stored == "alter-schluessel")
        #expect(AudiobookshelfCredentials(stored: "") == nil)
        #expect(AudiobookshelfCredentials(stored: "  ") == nil)
    }

    @Test func tokensSurviveTheKeychain() throws {
        let tokens = AudiobookshelfCredentials.tokens(access: "a.b.c", refresh: "d.e.f")
        #expect(AudiobookshelfCredentials(stored: tokens.stored) == tokens)
        let fields = try JSONDecoder().decode([String: String].self, from: Data(tokens.stored.utf8))
        #expect(fields == ["kind": "tokens", "access": "a.b.c", "refresh": "d.e.f"])
        #expect(tokens.bearer == "a.b.c")
        #expect(AudiobookshelfCredentials.apiKey("k").bearer == "k")
        #expect(tokens.isAPIKey == false)
        #expect(AudiobookshelfCredentials.apiKey("k").isAPIKey == true)
    }

    // MARK: Ablauf lesen und entscheiden

    @Test func readsExpiryFromTheToken() {
        let token = jwt(issued: now, expires: now.addingTimeInterval(43_200))
        #expect(TokenClaims(token)?.expires == now.addingTimeInterval(43_200))
        #expect(TokenClaims(token)?.issued == now)
        #expect(TokenClaims(jwt(expires: nil))?.expires == nil)
        #expect(TokenClaims("kein-token") == nil)
        #expect(TokenClaims("a.%%%.c") == nil)
    }

    @Test func renewsOnlyWhenTheTokenRunsOut() {
        func tokens(issued: Date? = nil, expires: Date?) -> AudiobookshelfCredentials {
            .tokens(access: jwt(issued: issued, expires: expires), refresh: "r")
        }
        #expect(tokens(expires: now.addingTimeInterval(3600)).needsRenewal(now: now) == false)
        #expect(tokens(expires: now.addingTimeInterval(-1)).needsRenewal(now: now) == true)
        // Kurz vor dem Ende zählt als abgelaufen, sonst läuft der Token unterwegs zum Server ab.
        #expect(tokens(expires: now.addingTimeInterval(20)).needsRenewal(now: now) == true)
        #expect(tokens(expires: now.addingTimeInterval(31)).needsRenewal(now: now) == false)
        // Alte Tokens ohne Ablauf und API-Schlüssel erneuern sich nie von selbst.
        #expect(tokens(expires: nil).needsRenewal(now: now) == false)
        #expect(AudiobookshelfCredentials.apiKey(jwt(expires: now.addingTimeInterval(-1))).needsRenewal(now: now, lasting: 99_999) == false)
    }

    @Test func aLongUseAsksForAFresherToken() {
        let hour: TimeInterval = 3600
        let old = AudiobookshelfCredentials.tokens(access: jwt(issued: now.addingTimeInterval(-10 * hour), expires: now.addingTimeInterval(2 * hour)), refresh: "r")
        #expect(old.needsRenewal(now: now, lasting: 6 * hour) == true)
        #expect(old.needsRenewal(now: now, lasting: hour) == false)
        // Ein eben ausgestellter Token wird nicht wieder erneuert, auch wenn der Server nur kurze ausgibt.
        let short = AudiobookshelfCredentials.tokens(access: jwt(issued: now.addingTimeInterval(-5), expires: now.addingTimeInterval(hour)), refresh: "r")
        #expect(short.needsRenewal(now: now, lasting: 6 * hour) == false)
    }

    // MARK: Erneuern

    @Test func anExpiredTokenIsRenewedBeforeTheRequest() async throws {
        let now = now
        let old = jwt(expires: now.addingTimeInterval(-60), mark: "alt")
        let fresh = jwt(expires: now.addingTimeInterval(3600), mark: "neu")
        let server = ServerStub.server { request in
            switch request.url?.path {
            case "/auth/refresh": (200, answer(access: fresh, refresh: "r2"))
            default: (200, Data(#"{"username":"hoerer"}"#.utf8))
            }
        }
        let kept = Kept()
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: old, refresh: "r1"), session: server.session, now: { now }) { kept.keep($0) }
        let client = AudiobookshelfClient(base: server.base, auth: auth, session: server.session)

        #expect(try await client.userName() == "hoerer")

        let renewals = ServerStub.requests(to: server.base, path: "/auth/refresh")
        #expect(renewals.count == 1)
        #expect(renewals.first?.value(forHTTPHeaderField: "x-refresh-token") == "r1")
        #expect(ServerStub.requests(to: server.base, path: "/api/me").map(bearer) == [fresh])
        #expect(kept.all == [.tokens(access: fresh, refresh: "r2")])
    }

    @Test func aRejectedTokenIsRenewedOnceAndTheRequestRepeated() async throws {
        let now = now
        // Der Server kann Tokens früher verwerfen, als ihr Ablauf sagt.
        let old = jwt(expires: now.addingTimeInterval(3600), mark: "alt")
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        let server = ServerStub.server { request in
            switch request.url?.path {
            case "/auth/refresh": (200, answer(access: fresh, refresh: "r2"))
            default: request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fresh)" ? (200, Data(#"{"username":"hoerer"}"#.utf8)) : (401, Data())
            }
        }
        let kept = Kept()
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: old, refresh: "r1"), session: server.session, now: { now }) { kept.keep($0) }
        let client = AudiobookshelfClient(base: server.base, auth: auth, session: server.session)

        #expect(try await client.userName() == "hoerer")

        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
        #expect(ServerStub.requests(to: server.base, path: "/api/me").map(bearer) == [old, fresh])
        #expect(kept.all == [.tokens(access: fresh, refresh: "r2")])
    }

    @Test func parallelRequestsRenewOnlyOnce() async throws {
        let now = now
        let old = jwt(expires: now.addingTimeInterval(3600), mark: "alt")
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        let server = ServerStub.server { request in
            switch request.url?.path {
            // Wie der Server: der Refresh-Token gilt nach dem Erneuern nicht mehr.
            case "/auth/refresh": request.value(forHTTPHeaderField: "x-refresh-token") == "r1" ? (200, answer(access: fresh, refresh: "r2")) : (401, Data())
            default: request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fresh)" ? (200, Data(#"{"username":"hoerer"}"#.utf8)) : (401, Data())
            }
        }
        let kept = Kept()
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: old, refresh: "r1"), session: server.session, now: { now }) { kept.keep($0) }

        let names = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 {
                // Jede Anfrage baut ihren eigenen Client, wie die App es tut; gemeinsam ist nur die Anmeldung.
                group.addTask { try await AudiobookshelfClient(base: server.base, auth: auth, session: server.session).userName() }
            }
            return try await group.reduce(into: [String]()) { $0.append($1) }
        }

        #expect(names == Array(repeating: "hoerer", count: 12))
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
        #expect(kept.all == [.tokens(access: fresh, refresh: "r2")])
    }

    @Test func parallelRequestsWithAnExpiredTokenRenewOnlyOnce() async throws {
        let now = now
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        let server = ServerStub.server { request in
            request.url?.path == "/auth/refresh" ? (200, answer(access: fresh, refresh: "r2")) : (200, Data(#"{"username":"hoerer"}"#.utf8))
        }
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(-1)), refresh: "r1"), session: server.session, now: { now }) { _ in }

        let tokens = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 { group.addTask { try await auth.token() } }
            return try await group.reduce(into: [String]()) { $0.append($1) }
        }

        #expect(tokens == Array(repeating: fresh, count: 12))
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
    }

    @Test func aRefusedRenewalAsksToSignInAgainAndStops() async throws {
        let now = now
        let server = ServerStub.server { request in
            request.url?.path == "/auth/refresh" ? (401, Data(#"{"error":"Refresh token expired"}"#.utf8)) : (401, Data())
        }
        let kept = Kept()
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(-1)), refresh: "r1"), session: server.session, now: { now }) { kept.keep($0) }
        let client = AudiobookshelfClient(base: server.base, auth: auth, session: server.session)

        await #expect(throws: MAError.authenticationFailed) { try await client.userName() }
        await #expect(throws: MAError.authenticationFailed) { try await client.userName() }
        await #expect(throws: MAError.authenticationFailed) { try await client.authorized().userName() }

        // Nach der Absage fragt die App den Server nicht wieder und wieder.
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
        #expect(ServerStub.requests(to: server.base, path: "/api/me").isEmpty)
        #expect(kept.all.isEmpty)
    }

    @Test func aServerThatFailsWhileRenewingIsTriedAgainLater() async throws {
        let now = now
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        let server = ServerStub.server { request in
            guard request.url?.path == "/auth/refresh" else { return (200, Data(#"{"username":"hoerer"}"#.utf8)) }
            return ServerStub.requests(to: request.url!.deletingLastPathComponent().deletingLastPathComponent(), path: "/auth/refresh").count == 1
                ? (502, Data()) : (200, answer(access: fresh, refresh: "r2"))
        }
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(-1)), refresh: "r1"), session: server.session, now: { now }) { _ in }

        // Ein Ausfall des Servers ist keine Absage: die Anmeldung bleibt und der nächste Versuch gelingt.
        await #expect(throws: MAError.server(code: 502, details: "HTTP 502")) { try await auth.token() }
        #expect(try await auth.token() == fresh)
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 2)
    }

    @Test func aTokenStillRejectedAfterRenewingIsNotTriedForever() async throws {
        let now = now
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        let server = ServerStub.server { request in
            request.url?.path == "/auth/refresh" ? (200, answer(access: fresh, refresh: "r2")) : (401, Data())
        }
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(3600)), refresh: "r1"), session: server.session, now: { now }) { _ in }
        let client = AudiobookshelfClient(base: server.base, auth: auth, session: server.session)

        await #expect(throws: MAError.invalidCredentials) { try await client.userName() }
        #expect(ServerStub.requests(to: server.base, path: "/api/me").count == 2)
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
    }

    // MARK: API-Schlüssel und Adressen für den Player

    @Test func anAPIKeyIsNeverRenewed() async throws {
        let server = ServerStub.server { _ in (401, Data()) }
        let client = AudiobookshelfClient(base: server.base, key: "schluessel", session: server.session)
        await #expect(throws: MAError.invalidCredentials) { try await client.userName() }
        #expect(ServerStub.requests(to: server.base, path: "/api/me").map(bearer) == ["schluessel"])
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").isEmpty)
    }

    @Test func streamAddressGetsAValidTokenFirst() async throws {
        let now = now
        let hour: TimeInterval = 3600
        // Gilt noch eine Stunde: reicht für eine Anfrage, nicht für ein Hörbuch am Stück.
        let old = jwt(issued: now.addingTimeInterval(-11 * hour), expires: now.addingTimeInterval(hour), mark: "alt")
        let fresh = jwt(issued: now, expires: now.addingTimeInterval(12 * hour), mark: "neu")
        let server = ServerStub.server { _ in (200, answer(access: fresh, refresh: "r2")) }
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: old, refresh: "r1"), session: server.session, now: { now }) { _ in }
        let client = AudiobookshelfClient(base: server.base, auth: auth, session: server.session)

        let short = try await client.authorized()
        #expect(short.streamURL(itemId: "c7b5", ino: "244230").absoluteString == "\(server.base.absoluteString)/api/items/c7b5/file/244230?token=\(old)")
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").isEmpty)

        let long = try await client.authorized(lasting: AudiobookshelfClient.longUse)
        #expect(long.streamURL(itemId: "c7b5", ino: "244230").absoluteString == "\(server.base.absoluteString)/api/items/c7b5/file/244230?token=\(fresh)")
        let file = AudiobookshelfClient.AudioFile(ino: "244230", index: 0, mimeType: nil, duration: nil, ext: "m4b", size: 1)
        #expect(long.downloadRequest(itemId: "c7b5", file: file).value(forHTTPHeaderField: "Authorization") == "Bearer \(fresh)")
        #expect(ServerStub.requests(to: server.base, path: "/auth/refresh").count == 1)
    }

    @Test func authorizedKeepsAnAPIKeyAsItIs() async throws {
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "schluessel")
        let signed = try await client.authorized(lasting: AudiobookshelfClient.longUse)
        #expect(signed.streamURL(itemId: "1", ino: "2").absoluteString == "https://abs.example/api/items/1/file/2?token=schluessel")
    }

    @Test func signOutEndsTheSessionOnTheServer() async throws {
        let now = now
        let server = ServerStub.server { _ in (200, Data()) }
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(3600)), refresh: "r1"), session: server.session, now: { now }) { _ in }
        await auth.signOut()
        let requests = ServerStub.requests(to: server.base, path: "/logout")
        #expect(requests.count == 1)
        #expect(requests.first?.httpMethod == "POST")
        #expect(requests.first?.value(forHTTPHeaderField: "x-refresh-token") == "r1")
        // Danach erneuert nichts mehr den abgemeldeten Token.
        await #expect(throws: MAError.authenticationFailed) { try await auth.token() }
    }

    @Test func signingOutDuringARenewalKeepsNothing() async throws {
        let now = now
        let fresh = jwt(expires: now.addingTimeInterval(7200), mark: "neu")
        // Die Antwort aufs Erneuern lässt auf sich warten, damit das Abmelden mitten hineinfällt.
        let server = ServerStub.server(slow: "/auth/refresh") { request in
            request.url?.path == "/auth/refresh" ? (200, answer(access: fresh, refresh: "r2")) : (200, Data())
        }
        let kept = Kept()
        let auth = AudiobookshelfAuth(base: server.base, credentials: .tokens(access: jwt(expires: now.addingTimeInterval(-1)), refresh: "r1"), session: server.session, now: { now }) { kept.keep($0) }

        let renewal = Task { try await auth.token() }
        while ServerStub.requests(to: server.base, path: "/auth/refresh").isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await auth.signOut()
        #expect(try await renewal.value == fresh)

        // Abgemeldet wird die Sitzung, wie der Server sie nach dem Erneuern kennt; im Schlüsselbund landet nichts mehr.
        #expect(ServerStub.requests(to: server.base, path: "/logout").map { $0.value(forHTTPHeaderField: "x-refresh-token") } == ["r2"])
        #expect(kept.all.isEmpty)
    }
}
