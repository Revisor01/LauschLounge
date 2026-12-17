import Foundation
import Testing
@testable import LauschLoungeKit

// Antworten am 05.12.2026 von der öffentlichen Navidrome-Demo (0.65) mitgeschnitten, auf wenige Einträge gekürzt, Adressen ersetzt.
@Suite("Subsonic")
struct SubsonicTests {
    private let client = SubsonicClient(base: URL(string: "https://192.0.2.10/navidrome")!, user: "anna", password: "geheim", salt: { "c19b2d" })

    private func query(_ url: URL?) -> [String: String] {
        let items = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func tokenLoginWithoutPassword() {
        let url = client.url("ping")
        let parts = query(url)
        // md5("geheim" + "c19b2d"), mit md5 -s nachgerechnet.
        #expect(parts["t"] == "2345c5584d4be6dd384a2fc6712872c6")
        #expect(parts["s"] == "c19b2d")
        #expect(parts["u"] == "anna")
        #expect(parts["v"] == "1.16.1")
        #expect(parts["c"] == "Lausch Lounge")
        #expect(parts["f"] == "json")
        #expect(parts["p"] == nil)
        #expect(url?.absoluteString.contains("geheim") == false)
        #expect(url?.path() == "/navidrome/rest/ping")
    }

    @Test func plusInNameStaysPlus() {
        let other = SubsonicClient(base: URL(string: "https://192.0.2.10")!, user: "a+b", password: "x", salt: { "s" })
        #expect(other.url("ping")?.absoluteString.contains("u=a%2Bb") == true)
        #expect(query(other.url("ping"))["u"] == "a+b")
    }

    // Mit API-Schlüssel steht nur der Schlüssel in der Adresse; Name und Token verbietet die Erweiterung.
    @Test func apiKeyStandsAlone() {
        let keyed = SubsonicClient(base: URL(string: "https://192.0.2.10/navidrome")!, apiKey: "k-123")
        let parts = query(keyed.url("ping"))
        #expect(parts["apiKey"] == "k-123")
        #expect(parts["u"] == nil)
        #expect(parts["t"] == nil)
        #expect(parts["s"] == nil)
        #expect(parts["p"] == nil)
        #expect(parts["v"] == "1.16.1")
        #expect(parts["c"] == "Lausch Lounge")
        #expect(parts["f"] == "json")
    }

    // Navidrome 0.65 antwortet auf einen falschen Schlüssel mit Code 44, am 06.12.2026 gegen den Testserver geprüft.
    @Test func wrongApiKeyIsCredentialsError() {
        let data = Data(#"{"subsonic-response":{"status":"failed","version":"1.16.1","type":"navidrome","error":{"code":44,"message":"Invalid API key"}}}"#.utf8)
        #expect(throws: MAError.invalidCredentials) { try Subsonic.body(from: data) }
    }

    @Test func wrongLoginIsCredentialsError() throws {
        #expect(throws: MAError.invalidCredentials) { try Subsonic.body(from: fixture("subsonic_error")) }
    }

    @Test func otherFailureKeepsCodeAndMessage() throws {
        let data = Data(#"{"subsonic-response":{"status":"failed","version":"1.16.1","error":{"code":70,"message":"Album not found"}}}"#.utf8)
        #expect(throws: MAError.server(code: 70, details: "Album not found")) { try Subsonic.body(from: data) }
    }

    @Test func albumList() throws {
        let page = try Subsonic.albums(from: fixture("subsonic_album_list"), size: 3, offset: 0)
        #expect(page.items.map(\.name) == ["netBloc Vol. 42: Live, The Universe & Everything", "netBloc Vol. 24: tiuqottigeloot", "Fairytale"])
        #expect(page.nextOffset == 3)
        let album = page.items[2]
        #expect(album.mediaType == .album)
        #expect(album.provider == "subsonic")
        #expect(album.itemId == "4ArIoYRbh0CaV7mFckEkXe")
        #expect(album.uri == "subsonic://album/4ArIoYRbh0CaV7mFckEkXe")
        #expect(album.artists.map(\.name) == ["Natasha Beller"])
        #expect(album.artists.first?.uri == "subsonic://artist/40opqiyTRvIX5R96ih5pDL")
        #expect(album.images == [MediaImage(type: "thumb", path: "al-4ArIoYRbh0CaV7mFckEkXe_e468b385c2afebf3", provider: "subsonic")])
        #expect(album.year == 2018)
        #expect(album.duration == 1841)
        #expect(album.details.tracks == 9)
        #expect(album.details.plays == 12360)
        #expect(album.details.rating == 10)
        #expect(album.details.genres == ["Trip-Hop"])
        #expect(album.details.added == Date(timeIntervalSince1970: 1_743_028_009))
    }

    @Test func shortPageEnds() throws {
        let page = try Subsonic.albums(from: fixture("subsonic_album_list"), size: 60, offset: 120)
        #expect(page.nextOffset == nil)
    }

    @Test func albumTracks() throws {
        let tracks = try Subsonic.albumTracks(from: fixture("subsonic_album"))
        #expect(tracks.map(\.name) == ["Feijão", "SYNESTHESIA", "Tomorrow's Here Today"])
        let track = tracks[0]
        #expect(track.mediaType == .track)
        #expect(track.uri == "subsonic://track/0uTqxDgHNaihj2pIciP0h8")
        #expect(track.artists.map(\.name) == ["Dr. Quandary"])
        #expect(track.album?.itemId == "6dGMsiesuYw9lti9yGIGWY")
        #expect(track.album?.uri == "subsonic://album/6dGMsiesuYw9lti9yGIGWY")
        #expect(track.trackNumber == 1)
        #expect(track.duration == 218)
        #expect(track.details.bytes == 5_365_035)
        #expect(track.details.plays == 3950)
        #expect(track.details.rating == 6)
        #expect(track.providerMappings.first?.url == "0uTqxDgHNaihj2pIciP0h8")
        // Null mit Spitze eins heißt: nie gemessen, also kein Ausgleich.
        #expect(track.details.gain == nil)
        #expect(track.details.albumGain == nil)
        #expect(tracks[1].details.rating == nil)
    }

    @Test func measuredGainIsKept() throws {
        let data = Data(#"{"subsonic-response":{"status":"ok","album":{"song":[{"id":"1","title":"Laut","replayGain":{"trackGain":-7.5,"albumGain":-6.25,"trackPeak":0.98}}]}}}"#.utf8)
        let track = try #require(try Subsonic.albumTracks(from: data).first)
        #expect(track.details.gain == -7.5)
        #expect(track.details.albumGain == -6.25)
    }

    @Test func folderEntriesAreSkipped() throws {
        let data = Data(#"{"subsonic-response":{"status":"ok","playlist":{"entry":[{"id":"d","title":"Ordner","isDir":true},{"id":"t","title":"Titel"}]}}}"#.utf8)
        #expect(try Subsonic.playlistTracks(from: data).map(\.itemId) == ["t"])
    }

    @Test func artistsFromAllIndexes() throws {
        let artists = try Subsonic.artists(from: fixture("subsonic_artists"))
        #expect(artists.map(\.name) == ["2 Mello", "Back On Earth", "Binaerpilot"])
        #expect(artists[1].uri == "subsonic://artist/04HrSORpypcLGNUdQp37gn")
        #expect(artists[1].mediaType == .artist)
        #expect(artists[1].images.first?.path == "ar-04HrSORpypcLGNUdQp37gn_cd791a083ebf42c2")
    }

    @Test func artistAlbums() throws {
        let albums = try Subsonic.artistAlbums(from: fixture("subsonic_artist"))
        #expect(albums.map(\.name) == ["Chrono Jigga"])
        #expect(albums.first?.year == 2013)
    }

    @Test func playlists() throws {
        let lists = try Subsonic.playlists(from: fixture("subsonic_playlists"))
        #expect(lists.map(\.name) == ["Amazing", "Demo Playlist"])
        #expect(lists[0].mediaType == .playlist)
        #expect(lists[0].uri == "subsonic://playlist/3fVxiSV2uJ3Wa9VJzkln2h")
        #expect(lists[0].details.tracks == 5)
        #expect(lists[0].duration == 1002)
        #expect(try Subsonic.playlistTracks(from: fixture("subsonic_playlist")).map(\.name) == ["Daniel", "Without You (Instrumental)"])
    }

    @Test func searchGroupsByKind() throws {
        let found = try Subsonic.search(from: fixture("subsonic_search"))
        #expect(found.artists.isEmpty)
        #expect(found.albums.map(\.itemId) == ["6oq0g9th4iTM8a0y0T88tr", "6dGMsiesuYw9lti9yGIGWY"])
        #expect(found.tracks.map(\.name) == ["Networking", "Microphone"])
    }

    @Test func starredAlbumsAndTracks() throws {
        let starred = try Subsonic.starred(from: fixture("subsonic_starred"))
        #expect(starred.albums.map(\.name) == ["My latin way", "Take to the Skies!"])
        #expect(starred.tracks.map(\.name) == ["Rain", "Forever Lost ft Lafa Taylor"])
    }

    @Test func serverNamesItself() throws {
        let data = Data(#"{"subsonic-response":{"status":"ok","version":"1.16.1","type":"navidrome","openSubsonic":true}}"#.utf8)
        #expect(try Subsonic.body(from: data).type == "navidrome")
        #expect(MediaSource(domain: "subsonic").kind == .subsonic)
        #expect(MediaSource(domain: "subsonic").name == "Subsonic")
    }

    @Test func randomSongsShareTheSongShape() throws {
        let data = Data(#"{"subsonic-response":{"status":"ok","randomSongs":{"song":[{"id":"r1","title":"Zufall"}]}}}"#.utf8)
        #expect(try Subsonic.songs(from: data).map(\.name) == ["Zufall"])
    }

    @Test func emptyListsReadAsEmpty() throws {
        let data = Data(#"{"subsonic-response":{"status":"ok","similarSongs2":{}}}"#.utf8)
        #expect(try Subsonic.songs(from: data).isEmpty)
    }

    @Test func streamTakesTheOriginal() throws {
        let track = try Subsonic.albumTracks(from: fixture("subsonic_album"))[0]
        let parts = query(client.streamURL(for: track))
        #expect(parts["id"] == "0uTqxDgHNaihj2pIciP0h8")
        #expect(parts["format"] == "raw")
        #expect(client.streamURL(for: track)?.path() == "/navidrome/rest/stream")
        let smaller = query(client.transcodedURL(for: track))
        #expect(smaller["format"] == "mp3")
        #expect(smaller["maxBitRate"] == "192")
    }

    @Test func foreignItemsGetNoStream() {
        let plex = MediaItem(itemId: "1", provider: "plex", name: "P", uri: "plex://track/1", mediaType: .track)
        #expect(client.streamURL(for: plex) == nil)
        #expect(client.transcodedURL(for: plex) == nil)
    }

    @Test func coverAtSize() {
        let parts = query(client.imageURL(coverArt: "al-1_ab", size: 300))
        #expect(parts["id"] == "al-1_ab")
        #expect(parts["size"] == "300")
    }

    @Test func nanosecondDates() {
        #expect(ISODate.parse("2026-12-04T21:42:50.796287437Z") == Date(timeIntervalSince1970: 1_796_420_570))
        #expect(ISODate.parse("2026-12-04T21:42:50Z") == Date(timeIntervalSince1970: 1_796_420_570))
        #expect(ISODate.parse("") == nil)
        #expect(ISODate.parse(nil) == nil)
    }
}
