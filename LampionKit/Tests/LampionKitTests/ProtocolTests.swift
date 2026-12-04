import Foundation
import Testing
@testable import LampionKit

@Suite("Nachrichten und Adressen")
struct ProtocolTests {
    @Test func parsesResult() {
        let message = IncomingMessage.parse(Data(#"{"message_id":"7","result":[1,2],"partial":true}"#.utf8))
        #expect(message == .result(id: "7", value: [1, 2], partial: true))
    }

    @Test func parsesNumericMessageId() {
        let message = IncomingMessage.parse(Data(#"{"message_id":7,"result":true}"#.utf8))
        #expect(message == .result(id: "7", value: true, partial: false))
    }

    @Test func parsesError() {
        let message = IncomingMessage.parse(Data(#"{"message_id":"3","error_code":20,"details":"Player not found"}"#.utf8))
        #expect(message == .error(id: "3", code: 20, details: "Player not found"))
    }

    @Test func parsesEventBeforeAnythingElse() {
        let message = IncomingMessage.parse(Data(#"{"event":"queue_time_updated","object_id":"q1","data":12.5,"result":1}"#.utf8))
        #expect(message == .event(MAEvent(name: "queue_time_updated", objectId: "q1", data: 12.5)))
    }

    @Test func parsesServerInfo() throws {
        let message = IncomingMessage.parse(try fixture("server_info"))
        guard case .serverInfo(let info) = message else { Issue.record("keine ServerInfo"); return }
        #expect(info.schemaVersion == 65)
    }

    @Test(arguments: [
        ("192.168.1.20", "http://192.168.1.20:8095"),
        ("music.local:8095", "http://music.local:8095"),
        ("http://music.local:8095/", "http://music.local:8095"),
        ("https://music.example.org", "https://music.example.org"),
        ("https://example.org/mass/", "https://example.org/mass"),
        (" music.local ", "http://music.local:8095")
    ])
    func parsesAddresses(input: String, expected: String) {
        #expect(ServerAddress(userInput: input)?.baseURL.absoluteString == expected)
    }

    @Test(arguments: ["", "ftp://x", "two words", "http://"])
    func rejectsInvalidAddresses(input: String) {
        #expect(ServerAddress(userInput: input) == nil)
    }

    @Test func derivesEndpoints() throws {
        let address = try #require(ServerAddress(userInput: "https://example.org/mass"))
        #expect(address.webSocketURL.absoluteString == "wss://example.org/mass/ws")
        #expect(address.apiURL.absoluteString == "https://example.org/mass/api")
        #expect(address.loginURL.absoluteString == "https://example.org/mass/auth/login")
        let plain = try #require(ServerAddress(userInput: "music.local"))
        #expect(plain.webSocketURL.absoluteString == "ws://music.local:8095/ws")
    }

    @Test func imageURLPrefersProxyId() throws {
        let address = try #require(ServerAddress(userInput: "music.local"))
        let image = MediaImage(path: "/x.jpg", provider: "plex--y", proxyId: "p77")
        #expect(address.imageURL(for: image, size: 256)?.absoluteString == "http://music.local:8095/imageproxy/p77?size=256")
    }

    @Test func imageSizeSnapsToServerSizes() {
        #expect(ServerAddress.proxySize(for: 0) == 0)
        #expect(ServerAddress.proxySize(for: 36) == 80)
        #expect(ServerAddress.proxySize(for: 120) == 160)
        #expect(ServerAddress.proxySize(for: 256) == 256)
        #expect(ServerAddress.proxySize(for: 300) == 512)
        #expect(ServerAddress.proxySize(for: 600) == 1024)
        #expect(ServerAddress.proxySize(for: 4000) == 1024)
    }

    @Test func imageURLQuotesPathTwice() throws {
        let address = try #require(ServerAddress(userInput: "music.local"))
        let image = MediaImage(path: "/library/a b.jpg", provider: "plex--y")
        let url = address.imageURL(for: image, size: 300)?.absoluteString
        #expect(url == "http://music.local:8095/imageproxy?path=%252Flibrary%252Fa%2520b.jpg&provider=plex--y&size=512")
    }

    @Test func remoteImageGoesThroughOwnServerWhenResized() throws {
        let address = try #require(ServerAddress(userInput: "music.local"))
        let image = MediaImage(path: "https://cdn.example/c.jpg", provider: "spotify", remotelyAccessible: true)
        #expect(address.imageURL(for: image)?.absoluteString == "https://cdn.example/c.jpg")
        let resized = try #require(address.imageURL(for: image, size: 200)?.absoluteString)
        #expect(resized.hasPrefix("http://music.local:8095/imageproxy?path="))
        #expect(!resized.contains("weserv"))
    }

    @Test func resolvesRelativePlayerImages() throws {
        let address = try #require(ServerAddress(userInput: "music.local"))
        #expect(address.resolve(imageURLString: "/imageproxy/abc?size=256")?.absoluteString == "http://music.local:8095/imageproxy/abc?size=256")
        #expect(address.resolve(imageURLString: "https://x.example/a.jpg")?.absoluteString == "https://x.example/a.jpg")
        #expect(address.resolve(imageURLString: "") == nil)
    }
}

@Suite("Token nur an den eigenen Server")
struct ServerOwnershipTests {
    private let address = ServerAddress(baseURL: URL(string: "http://192.0.2.10:8095")!)

    @Test func ownImageProxyGetsTheToken() {
        #expect(address.owns(URL(string: "http://192.0.2.10:8095/imageproxy?path=x&size=300")!))
    }

    @Test(arguments: [
        "https://media.example.org/cover.jpg",
        "http://192.0.2.10:8096/imageproxy",
        "https://192.0.2.10:8095/imageproxy",
        "http://192.0.2.11:8095/imageproxy",
    ])
    func otherHostsDoNot(_ url: String) {
        #expect(!address.owns(URL(string: url)!))
    }

    @Test func defaultPortCountsAsThePort() {
        let https = ServerAddress(baseURL: URL(string: "https://music.example.org")!)
        #expect(https.owns(URL(string: "https://music.example.org:443/imageproxy")!))
        #expect(!https.owns(URL(string: "http://music.example.org/imageproxy")!))
    }
}
