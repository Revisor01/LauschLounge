import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Plex")
struct PlexTests {
    // Antwort von /library/metadata/{id} am 04.12.2026 gegen Plex 1.43.6 mitgeschnitten, auf die gelesenen Felder gekürzt.
    @Test func readsTheTrackFile() throws {
        let part = try Plex.part(from: fixture("plex_track"))
        #expect(part.key == "/library/parts/22162/1459781825/file.m4a")
        #expect(part.size == 21_963_637)
        #expect(part.format == "m4a")
    }

    @Test func downloadAsksForTheOriginal() throws {
        let part = try Plex.part(from: fixture("plex_track"))
        let request = PlexServerClient(base: URL(string: "http://plex.example:32400")!, token: "t", clientId: "c").downloadRequest(part)
        #expect(request.url?.absoluteString == "http://plex.example:32400/library/parts/22162/1459781825/file.m4a?download=1")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "t")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "c")
    }

    // Aufbau nach der Plex-Doku zu /api/v2/resources, Werte erfunden: ohne Anmeldung ließ sich keine echte Antwort holen.
    @Test func serversOwnFirstAndHomeAddressFirst() throws {
        let servers = try Plex.servers(from: fixture("plex_resources"))
        #expect(servers.map(\.name) == ["Heimserver", "Freundesserver"])
        #expect(servers[0].addressesToTry.map(\.absoluteString) == [
            "http://192.0.2.10:32400", "https://203-0-113-7.abc.plex.direct:32400", "https://198-51-100-1.abc.plex.direct:8443",
        ])
        #expect(servers[0].accessToken == "server-token")
    }

    // Feldnamen am 05.12.2026 von plex.tv/api/v2/user abgelesen, Werte erfunden.
    @Test func accountShowsItsName() throws {
        let user = try Plex.user(from: fixture("plex_user"))
        #expect(user.uuid == "a1b2c3d4e5f60718")
        #expect(user.name == "Anna B.")
        #expect(user.restricted == false)
    }

    @Test func managedUserWithoutFriendlyNameKeepsTitle() throws {
        let user = try Plex.user(from: Data(#"{"id":7,"uuid":"k1","title":"Kinder","friendlyName":null,"username":null,"restricted":true}"#.utf8))
        #expect(user.name == "Kinder")
        #expect(user.restricted == true)
    }

    // Aufbau am 05.12.2026 von plex.tv/api/v2/home/users abgelesen, Werte erfunden.
    @Test func homeUsersWithRestrictedFirst() throws {
        let users = try Plex.homeUsers(from: fixture("plex_home_users"))
        #expect(users.map(\.name) == ["Kinderzimmer", "Anna", "Ben"])
        #expect(users[0].restricted == true)
        #expect(users[0].protected == false)
        #expect(users[1].protected == true)
        #expect(users[1].admin == true)
    }

    @Test func switchingCarriesPinAndOwnerToken() throws {
        let account = PlexAccount(clientId: "cid-1")
        let request = try account.switchRequest(uuid: "c3d4e5f607182930", pin: "1234", token: "tok-owner")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/api/v2/home/users/c3d4e5f607182930/switch")
        #expect(URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: "pin", value: "1234")])
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "tok-owner")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "cid-1")
        let open = try account.switchRequest(uuid: "c3d4e5f607182930", pin: nil, token: "tok-owner")
        #expect(open.url?.query() == nil)
    }

    // Eine kaputte Kennung von plex.tv beendet die App nicht.
    @Test func switchingRefusesAnOddUserId() throws {
        let account = PlexAccount(clientId: "cid-1")
        #expect(throws: MAError.unexpectedResponse) { try account.switchRequest(uuid: "a b", pin: nil, token: "t") }
        #expect(throws: MAError.unexpectedResponse) { try account.switchRequest(uuid: "../../user", pin: nil, token: "t") }
        #expect(throws: MAError.unexpectedResponse) { try account.switchRequest(uuid: "", pin: nil, token: "t") }
        #expect(try account.switchRequest(uuid: "k1-b2", pin: nil, token: "t").url?.path() == "/api/v2/home/users/k1-b2/switch")
    }

    // Die Anfrage nach der Kennung des Servers geht an fremde Adressen, darum ohne Token.
    @Test func identityIsAskedWithoutToken() {
        let request = PlexServerClient(base: URL(string: "http://192.0.2.10:32400")!, token: "geheim", clientId: "c").identityRequest
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/identity")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == nil)
        #expect(request.value(forHTTPHeaderField: "X-Plex-Client-Identifier") == "c")
        #expect(request.url?.query() == nil)
    }

    // Aufbau von /identity nach der Plex-Doku, Werte erfunden.
    @Test func readsTheServersIdentity() {
        #expect(Plex.machineIdentifier(from: Data(#"{"MediaContainer":{"size":0,"claimed":true,"machineIdentifier":"abc123","version":"1.43.0"}}"#.utf8)) == "abc123")
        #expect(Plex.machineIdentifier(from: Data(#"<?xml version="1.0"?><MediaContainer size="0" claimed="1" machineIdentifier="abc123" version="1.43.0"/>"#.utf8)) == "abc123")
        #expect(Plex.machineIdentifier(from: Data(#"{"MediaContainer":{"size":0}}"#.utf8)) == nil)
        #expect(Plex.machineIdentifier(from: Data("<html>Router</html>".utf8)) == nil)
    }

    @Test func onlyTheChosenServerGetsTheToken() throws {
        let local = try #require(URL(string: "http://192.168.1.10:32400"))
        let direct = try #require(URL(string: "https://192-168-1-10.abc.plex.direct:32400"))
        // Ein anderes Gerät unter derselben Adresse in einem fremden Netz.
        #expect(Plex.trusts(local, answered: "fremd", expected: "abc123") == false)
        #expect(Plex.trusts(local, answered: nil, expected: "abc123") == false)
        #expect(Plex.trusts(local, answered: "abc123", expected: nil) == false)
        #expect(Plex.trusts(direct, answered: "fremd", expected: "abc123") == false)
        // Der gewählte Server, oder ohne bekannte Kennung eine Adresse mit geprüftem Zertifikat.
        #expect(Plex.trusts(local, answered: "abc123", expected: "abc123"))
        #expect(Plex.trusts(direct, answered: "abc123", expected: nil))
        #expect(Plex.sendsTokenUnchecked(local) == false)
        #expect(Plex.sendsTokenUnchecked(direct))
    }

    @Test func reachableOnlyWhereTheChosenServerAnswers() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [IdentityStub.self]
        let session = URLSession(configuration: configuration)
        let stranger = PlexServerClient(base: URL(string: "http://192.0.2.66:32400")!, token: "geheim", clientId: "c", session: session)
        #expect(await stranger.reachable(machineIdentifier: "abc123") == false)
        let own = PlexServerClient(base: URL(string: "http://192.0.2.10:32400")!, token: "geheim", clientId: "c", session: session)
        #expect(await own.reachable(machineIdentifier: "abc123"))
        #expect(IdentityStub.tokensSeen.isEmpty)
    }

    @Test func switchAnswerHoldsTheUsersToken() throws {
        #expect(try Plex.switchedToken(from: Data(#"{"id":1003,"uuid":"c3d4e5f607182930","title":"Kinder","authToken":"tok-kind"}"#.utf8)) == "tok-kind")
        #expect(throws: MAError.unexpectedResponse) { try Plex.switchedToken(from: Data(#"{"id":1003,"authToken":""}"#.utf8)) }
    }

    @Test func signInPageCarriesCodeAndClient() {
        let url = Plex.signInURL(code: "abc", clientId: "client-1").absoluteString
        #expect(url.hasPrefix("https://app.plex.tv/auth#?"))
        #expect(url.contains("clientID=client-1"))
        #expect(url.contains("code=abc"))
    }

    // Mapping wie music/tracks/library_items am 04.12.2026 es liefert.
    @Test func trackKnowsItsPlexKeyAndServer() {
        let track = MediaItem(
            itemId: "9", provider: "library", name: "★", uri: "library://track/9", mediaType: .track,
            providerMappings: [ProviderMapping(itemId: "/library/metadata/23843", providerDomain: "plex", providerInstance: "plex--x",
                                               url: "http://192.0.2.10:32400#!/server/0123456789abcdef0123456789abcdef01234567/details?key=%2Flibrary%2Fmetadata%2F23842")]
        )
        #expect(track.plexRatingKey == "23843")
        #expect(track.plexServerId == "0123456789abcdef0123456789abcdef01234567")
        // Die Seite in der Mapping-URL ist keine Datei.
        #expect(track.downloadURL == nil)
    }
}

@Suite("Geladene Musik")
struct DownloadedMusicTests {
    private func track(_ n: Int?, disc: Int? = nil) throws -> MediaItem {
        var raw: [String: Any] = ["item_id": "\(n ?? 0)", "provider": "library", "name": "T\(n ?? 0)", "uri": "library://track/\(n ?? 0)", "media_type": "track"]
        if let n { raw["track_number"] = n }
        if let disc { raw["disc_number"] = disc }
        return try JSONDecoder().decode(MediaItem.self, from: JSONSerialization.data(withJSONObject: raw))
    }

    @Test func albumOrderByDiscAndTrack() throws {
        let entries: [(Int, Int, Double)] = [(3, 1, 5.0), (1, 2, 1.0), (1, 1, 9.0), (2, 1, 2.0)]
        let records = try entries.map { n, disc, added in
            DownloadRecord(item: try track(n, disc: disc), podcast: nil, fileName: "\(disc)-\(n)", bytes: 1, added: Date(timeIntervalSince1970: added))
        }
        #expect(DownloadRecord.albumOrder(records).map(\.fileName) == ["1-1", "1-2", "1-3", "2-1"])
    }

    @Test func withoutNumbersTheLoadingOrderStays() throws {
        let records = try [(nil, 5.0), (nil, 1.0), (7, 3.0)].enumerated().map { index, entry in
            DownloadRecord(item: try track(entry.0), podcast: nil, fileName: "f\(index)", bytes: 1, added: Date(timeIntervalSince1970: entry.1))
        }
        #expect(DownloadRecord.albumOrder(records).map(\.fileName) == ["f1", "f2", "f0"])
    }
}

/// Antwortet auf /identity: unter .10 der eigene Server, sonst ein fremder; merkt sich mitgeschickte Token.
private final class IdentityStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var tokens: [String] = []
    static var tokensSeen: [String] { lock.withLock { tokens } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        if let token = request.value(forHTTPHeaderField: "X-Plex-Token") { Self.lock.withLock { Self.tokens.append(token) } }
        let id = request.url?.host() == "192.0.2.10" ? "abc123" : "fremd"
        let body = Data(#"{"MediaContainer":{"size":0,"machineIdentifier":"\#(id)"}}"#.utf8)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
