import Foundation
import Testing
@testable import LauschLoungeKit

/// Hält die Anfragen eines Testlaufs fest; der Client ruft den Transport nacheinander auf.
private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    func add(_ request: URLRequest) { lock.withLock { stored.append(request) } }
    var requests: [URLRequest] { lock.withLock { stored } }
}

private func response(_ request: URLRequest, status: Int = 200) -> HTTPURLResponse {
    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
}

@Suite("Radio-Browser")
struct RadioBrowserTests {
    // Antworten von de2.api.radio-browser.info am 04.12.2026 mitgeschnitten, auf die gelesenen Felder gekürzt.
    // In radio_search.json steht an dritter Stelle ein echter Sender mit lastcheckok 0 aus derselben Datenbank.
    @Test func searchSkipsBrokenStations() throws {
        let stations = try RadioBrowser.stations(from: fixture("radio_search"))
        #expect(stations.count == 5)
        #expect(!stations.map(\.uuid).contains("c2698fb7-f7ec-401d-904f-ef4284501bd9"))
        #expect(stations.map(\.name) == ["NDR 2", "NDR 2 (Hamburg)", "NDR 2 Hamburg", "NDR 2 (Mecklenburg-Vorpommern)", "NDR 2"])
    }

    @Test func stationBecomesRadioItem() throws {
        let item = try #require(try RadioBrowser.items(from: fixture("radio_search")).first)
        #expect(item.itemId == "9e3b0f8e-95d3-11e9-a605-52543be04c81")
        #expect(item.provider == "radio")
        #expect(item.uri == "radio://station/9e3b0f8e-95d3-11e9-a605-52543be04c81")
        #expect(item.mediaType == .radio)
        #expect(item.name == "NDR 2")
        #expect(item.images == [MediaImage(type: "thumb", path: "https://www.ndr.de//apple-touch-icon-57x57.png", provider: "radio", remotelyAccessible: true)])
        #expect(item.providerMappings == [ProviderMapping(
            itemId: "9e3b0f8e-95d3-11e9-a605-52543be04c81", providerDomain: "radio", providerInstance: "radio",
            url: "https://icecast.ndr.de/ndr/ndr2/niedersachsen/mp3/128/stream.mp3"
        )])
        #expect(item.details.genres == ["pop"])
        #expect(item.details.description == "MP3, 128 kbps")
        #expect(item.details.links == [ItemLink(type: "website", url: "https://www.ndr.de/ndr2/index.html")])
        #expect(item.publisher == "Germany")
    }

    @Test func stationWithoutFaviconHasNoImage() throws {
        let items = try RadioBrowser.items(from: fixture("radio_search"))
        #expect(items[4].itemId == "cb1893b5-70a6-4cf7-a520-b91afdaa3a0a")
        #expect(items[4].images.isEmpty)
        #expect(items[1].details.genres == ["80s", "90s", "contemporary hits", "pop"])
    }

    @Test func topStationsOfACountry() throws {
        let items = try RadioBrowser.items(from: fixture("radio_top"))
        #expect(items.map(\.name) == ["MANGORADIO", "90s90s Hits", "90s90s HipHop & Rap", "Sunshine Live - Die 90er", "TranceBase.FM - AAC HD 256k"])
        // Bitrate 0 heißt unbekannt und erscheint nicht.
        #expect(items[1].details.description == "MP3")
        #expect(items[4].details.description == "AAC, 256 kbps")
    }

    @Test func stationsByTag() throws {
        let items = try RadioBrowser.items(from: fixture("radio_tag"))
        #expect(items.count == 3)
        #expect(items[1].name == "101 SMOOTH JAZZ")
        #expect(items[1].details.genres == ["easy listening", "jazz", "smooth jazz"])
        #expect(items[1].publisher == "The United States Of America")
    }

    @Test func fallsBackToTheListedAddress() throws {
        let json = #"[{"stationuuid":"u1","name":" Ohne Auflösung ","url":"http://stream.example/live","url_resolved":"","favicon":"","tags":"","lastcheckok":1},{"stationuuid":"u2","name":"Leer","url":"","url_resolved":"","lastcheckok":1}]"#
        let items = try RadioBrowser.items(from: Data(json.utf8))
        #expect(items.count == 1)
        #expect(items[0].name == "Ohne Auflösung")
        #expect(items[0].providerMappings.first?.url == "http://stream.example/live")
        #expect(items[0].details.genres == [])
        #expect(items[0].publisher == nil)
    }

    // Eine Homepage aus der freien Datenbank darf kein Skript oder fremdes App-Schema sein.
    @Test func homepageOnlyAsWebPage() throws {
        let json = #"[{"stationuuid":"u1","name":"Skript","url":"http://stream.example/a","homepage":"javascript:alert(1)","lastcheckok":1},{"stationuuid":"u2","name":"Netz","url":"http://stream.example/b","homepage":"https://station.example","lastcheckok":1}]"#
        let items = try RadioBrowser.items(from: Data(json.utf8))
        #expect(items[0].details.links == [])
        #expect(items[1].details.links == [ItemLink(type: "website", url: "https://station.example")])
    }

    @Test func requestsCarryQueryAndUserAgent() {
        let search = RadioBrowser.searchRequest(name: "NDR 2", limit: 20)
        #expect(search.url?.absoluteString == "https://de1.api.radio-browser.info/json/stations/search?name=NDR%202&hidebroken=true&order=votes&reverse=true&limit=20&offset=0")
        #expect(search.value(forHTTPHeaderField: "User-Agent") == "Lausch Lounge")

        let top = RadioBrowser.topRequest(countryCode: "de", by: .clicks, limit: 10, host: "de2.api.radio-browser.info")
        #expect(top.url?.absoluteString == "https://de2.api.radio-browser.info/json/stations/search?countrycode=DE&hidebroken=true&order=clickcount&reverse=true&limit=10")

        let tag = RadioBrowser.tagRequest("Smooth Jazz", limit: 5)
        #expect(tag.url?.absoluteString == "https://de1.api.radio-browser.info/json/stations/bytag/smooth%20jazz?hidebroken=true&order=votes&reverse=true&limit=5")

        let byId = RadioBrowser.stationsRequest(uuids: ["a", "b"])
        #expect(byId.url?.absoluteString == "https://de1.api.radio-browser.info/json/stations/byuuid?uuids=a,b")

        let click = RadioBrowser.clickRequest(uuid: "9e3b0f8e-95d3-11e9-a605-52543be04c81")
        #expect(click.url?.absoluteString == "https://de1.api.radio-browser.info/json/url/9e3b0f8e-95d3-11e9-a605-52543be04c81")
        #expect(click.httpMethod == "GET")
        #expect(click.value(forHTTPHeaderField: "User-Agent") == "Lausch Lounge")
    }

    @Test func clickAnswerCarriesTheStream() throws {
        let result = try RadioBrowser.clickResult(from: fixture("radio_click"))
        #expect(result.ok == true)
        #expect(result.url == "https://icecast.ndr.de/ndr/ndr2/niedersachsen/mp3/128/stream.mp3")
    }

    // Antwort von /json/servers am 04.12.2026: je Server ein Eintrag für IPv4 und IPv6.
    @Test func mirrorListWithoutDuplicates() throws {
        let json = #"[{"ip":"91.98.4.78","name":"de1.api.radio-browser.info"},{"ip":"2a01:4f8:1c1d:699::1","name":"de1.api.radio-browser.info"},{"ip":"203.0.113.9","name":"de2.api.radio-browser.info"}]"#
        #expect(try RadioBrowser.hosts(from: Data(json.utf8)) == ["de1.api.radio-browser.info", "de2.api.radio-browser.info"])
    }

    @Test func uuidFromURI() {
        #expect(RadioBrowser.uuid(fromURI: "radio://station/abc-1") == "abc-1")
        #expect(RadioBrowser.uuid(fromURI: "radio://station/") == nil)
        #expect(RadioBrowser.uuid(fromURI: "spotify:track:abc") == nil)
    }

    @Test func favouritesComeBackInStoredOrder() async throws {
        let data = try fixture("radio_byuuid")
        let client = RadioBrowserClient(transport: { request in (data, response(request)) })
        let items = try await client.stations(uuids: ["9e3b0f8e-95d3-11e9-a605-52543be04c81", "gone", "78012206-1aa1-11e9-a80b-52543be04c81"])
        #expect(items.map(\.name) == ["NDR 2", "MANGORADIO"])
    }

    @Test func movesToTheNextMirrorWhenOneFails() async throws {
        let log = RequestLog()
        let data = try fixture("radio_top")
        let client = RadioBrowserClient(hosts: ["a.example", "b.example"], transport: { request in
            log.add(request)
            if request.url?.host == "a.example" { throw URLError(.cannotConnectToHost) }
            return (data, response(request))
        })
        let first = try await client.top(countryCode: "DE")
        #expect(first.count == 5)
        _ = try await client.top(countryCode: "DE")
        // Der zweite Aufruf beginnt beim Spiegel, der zuletzt geantwortet hat.
        #expect(log.requests.compactMap(\.url?.host) == ["a.example", "b.example", "b.example"])
    }

    @Test func serverErrorTriesNextMirrorClientErrorDoesNot() async throws {
        let log = RequestLog()
        let client = RadioBrowserClient(hosts: ["a.example", "b.example"], transport: { request in
            log.add(request)
            return (Data(), response(request, status: request.url?.host == "a.example" ? 503 : 404))
        })
        await #expect(throws: MAError.server(code: 404, details: "HTTP 404")) {
            try await client.search("x")
        }
        #expect(log.requests.compactMap(\.url?.host) == ["a.example", "b.example"])
    }

    @Test func allMirrorsDownReportsLastError() async throws {
        let client = RadioBrowserClient(hosts: ["a.example"], transport: { request in
            (Data(), response(request, status: 502))
        })
        await #expect(throws: MAError.server(code: 502, details: "HTTP 502")) {
            try await client.search("x")
        }
    }
}
