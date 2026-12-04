import Foundation
import Testing
@testable import LampionKit

@Suite("Adresse für unterwegs")
struct RemoteAddressTests {
    @Test func accountsSavedBeforeStillLoad() throws {
        let old = #"{"address":{"baseURL":"http://music.local:8095"},"username":"simon","serverName":"Zuhause"}"#
        let account = try JSONDecoder().decode(Account.self, from: Data(old.utf8))
        #expect(account.remoteAddress == nil)
        #expect(account.addresses.map(\.baseURL.absoluteString) == ["http://music.local:8095"])
    }

    @Test func homeComesFirst() throws {
        let home = try #require(ServerAddress(userInput: "music.local"))
        let away = try #require(ServerAddress(userInput: "https://music.example.org"))
        let account = Account(address: home, username: "simon", serverName: nil).with(remoteAddress: away)
        #expect(account.addresses == [home, away])
        let again = try JSONDecoder().decode(Account.self, from: JSONEncoder().encode(account))
        #expect(again.remoteAddress == away)
        #expect(account.with(remoteAddress: home).addresses == [home])
    }

    @Test func singleAddressIsTakenWithoutAsking() async throws {
        let home = try #require(ServerAddress(userInput: "music.invalid"))
        #expect(await ServerAddress.firstReachable([home], within: 0.1) == home)
        #expect(await ServerAddress.firstReachable([], within: 0.1) == nil)
    }
}
