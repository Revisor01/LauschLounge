import Foundation
import Testing
@testable import LauschLoungeKit

// Antworten am 05.12.2026 von der öffentlichen Jellyfin-Demo (12.4) mitgeschnitten, gekürzt, Sitzungsdaten und Schlüssel ersetzt.
@Suite("Jellyfin")
struct JellyfinTests {
    private let client = JellyfinClient(base: URL(string: "https://192.0.2.20/jellyfin")!, userId: "u1", token: "tok-1", deviceId: "dev-1")

    private func query(_ url: URL?) -> [String: String] {
        let items = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func signInKeepsToken() throws {
        let session = try Jellyfin.session(from: fixture("jellyfin_auth"))
        #expect(session.userId == "4ed1b8b42a7c4ea682f0fe5d08d4e278")
        #expect(session.token == "tok-1")
    }

    @Test func emptyTokenIsNoSession() {
        let data = Data(#"{"User":{"Id":"u"},"AccessToken":""}"#.utf8)
        #expect(throws: MAError.unexpectedResponse) { try Jellyfin.session(from: data) }
    }

    @Test func headerNamesClientAndToken() {
        #expect(Jellyfin.authorization(deviceId: "dev-1", token: nil) == #"MediaBrowser Client="Lausch Lounge", Device="iPhone", DeviceId="dev-1", Version="1""#)
        #expect(Jellyfin.authorization(deviceId: "dev-1", token: "tok-1").hasSuffix(#", Token="tok-1""#))
    }

    @Test func requestsCarryUserAndHeader() throws {
        let request = try #require(client.request("Items", ["IncludeItemTypes": "MusicAlbum"], start: 60, limit: 30))
        let parts = query(request.url)
        #expect(parts["userId"] == "u1")
        #expect(parts["StartIndex"] == "60")
        #expect(parts["Limit"] == "30")
        #expect(parts["Fields"] == "Genres,DateCreated,ChildCount,ProductionYear,MediaSources")
        #expect(parts["ApiKey"] == nil)
        #expect(request.url?.path() == "/jellyfin/Items")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.contains(#"Token="tok-1""#) == true)
    }

    @Test func albumsPage() throws {
        let page = try Jellyfin.page(from: fixture("jellyfin_albums"), offset: 0)
        #expect(page.items.map(\.name) == ["Nemesis", "Promo", "Thraximundar"])
        // Die Demo zählt vier Alben, drei sind gekürzt mitgeschnitten.
        #expect(page.nextOffset == 3)
        let album = page.items[1]
        #expect(album.mediaType == .album)
        #expect(album.provider == "jellyfin")
        #expect(album.uri == "jellyfin://album/920673748d7c8a4aa03144614f1f947f")
        // Die Demo führt denselben Künstler in zwei Schreibweisen als Albumkünstler.
        #expect(album.artists.map(\.name) == ["Binärpilot", "Binaerpilot"])
        #expect(album.year == 2004)
        #expect(album.duration == 300)
        #expect(album.details.tracks == 2)
        #expect(album.details.genres == ["Electronic"])
        #expect(album.details.albumGain == -8.1)
        #expect(album.details.gain == nil)
        #expect(album.images == [MediaImage(type: "thumb", path: "920673748d7c8a4aa03144614f1f947f", provider: "jellyfin")])
        // Ohne eigenes Bild bleibt die Liste leer.
        #expect(page.items[2].images.isEmpty)
    }

    @Test func lastPageEnds() throws {
        let page = try Jellyfin.page(from: fixture("jellyfin_albums"), offset: 1)
        #expect(page.nextOffset == nil)
    }

    @Test func albumTrack() throws {
        let track = try #require(try Jellyfin.items(from: fixture("jellyfin_album_tracks")).first)
        #expect(track.mediaType == .track)
        #expect(track.name == "Jellyfin")
        #expect(track.uri == "jellyfin://track/90b750a2cec4eb338c0dab3b40b8bb13")
        #expect(track.artists.map(\.name) == ["Leap Fidei"])
        #expect(track.album?.itemId == "f7e6d83954e06a0d46724a6068fa21ff")
        #expect(track.album?.name == "Nemesis")
        #expect(track.trackNumber == 10)
        #expect(track.duration == 183.0508539)
        #expect(track.details.bytes == 17_494_001)
        #expect(track.details.plays == 49)
        #expect(track.details.gain == -4.3999996)
        #expect(track.details.lastPlayed == Date(timeIntervalSince1970: 1_796_429_194))
        #expect(track.images.first?.path == "90b750a2cec4eb338c0dab3b40b8bb13")
        #expect(track.providerMappings.first?.url == "90b750a2cec4eb338c0dab3b40b8bb13")
    }

    @Test func playlistKeepsOnlyMusic() throws {
        let items = try Jellyfin.items(from: fixture("jellyfin_playlist_items"))
        // Die Folge einer Serie in derselben Playlist fällt heraus.
        #expect(items.map(\.name) == ["Thunderdays", "Cornered! (Promo Edit)", "Bend"])
        // Ohne eigenes Bild nimmt der Titel das Cover seines Albums.
        #expect(items[0].images.first?.path == items[0].album?.itemId)
    }

    @Test func videoPlaylistsStayOut() throws {
        let lists = try Jellyfin.items(from: fixture("jellyfin_playlists"))
        #expect(lists.map(\.name) == ["Binaerpilot"])
        #expect(lists.first?.details.tracks == 9)
        #expect(lists.first?.mediaType == .playlist)
    }

    @Test func artists() throws {
        let page = try Jellyfin.page(from: fixture("jellyfin_artists"), offset: 0)
        #expect(page.items.map(\.name) == ["Binaerpilot", "Binärpilot", "Joshua Boniface"])
        #expect(page.items[0].mediaType == .artist)
        #expect(page.items[0].duration == nil)
    }

    // Die eigene Künstlerliste von Jellyfin braucht bei großen Bibliotheken über eine Minute.
    @Test func artistsComeFromTheItemIndex() throws {
        let request = try #require(client.artistsRequest(start: 100, limit: 100))
        let parts = query(request.url)
        #expect(request.url?.path() == "/jellyfin/Items")
        #expect(parts["IncludeItemTypes"] == "MusicArtist")
        #expect(parts["Recursive"] == "true")
        #expect(parts["SortBy"] == "SortName")
        #expect(parts["StartIndex"] == "100")
        #expect(parts["userId"] == "u1")
    }

    @Test func favoritesSortIntoAlbumsAndTracks() throws {
        let found = try Jellyfin.search(from: fixture("jellyfin_favorites"))
        #expect(found.albums.map(\.name) == ["Nemesis", "Thraximundar"])
        #expect(found.tracks.map(\.name) == ["Bend"])
        #expect(found.artists.isEmpty)
    }

    @Test func bareArrayFromLatest() throws {
        let data = Data(#"[{"Id":"a1","Type":"MusicAlbum","Name":"Neu"}]"#.utf8)
        #expect(try Jellyfin.items(from: data).map(\.name) == ["Neu"])
    }

    @Test func streamAndSmallerFile() throws {
        let track = try #require(try Jellyfin.items(from: fixture("jellyfin_album_tracks")).first)
        let stream = client.streamURL(for: track)
        #expect(stream?.path() == "/jellyfin/Audio/90b750a2cec4eb338c0dab3b40b8bb13/stream")
        #expect(query(stream)["static"] == "true")
        #expect(query(stream)["ApiKey"] == "tok-1")
        let smaller = client.transcodedURL(for: track)
        #expect(smaller?.path() == "/jellyfin/Audio/90b750a2cec4eb338c0dab3b40b8bb13/stream.mp3")
        #expect(query(smaller)["audioBitRate"] == "192000")
    }

    @Test func coversGoWithoutToken() {
        let url = client.imageURL(itemId: "abc", size: 300)
        #expect(url?.path() == "/jellyfin/Items/abc/Images/Primary")
        #expect(query(url)["fillWidth"] == "300")
        #expect(url?.absoluteString.contains("tok-1") == false)
    }

    @Test func foreignItemsGetNoStream() {
        let other = MediaItem(itemId: "1", provider: "subsonic", name: "S", uri: "subsonic://track/1", mediaType: .track)
        #expect(client.streamURL(for: other) == nil)
    }

    // Ein API-Schlüssel gehört keinem Benutzer; die App sucht den genannten in der Benutzerliste, Groß- und Kleinschreibung egal.
    @Test func apiKeyFindsTheNamedUser() throws {
        let data = Data(#"[{"Name":"kind","Id":"u-kind"},{"Name":"Simon","Id":"u-simon"}]"#.utf8)
        #expect(try Jellyfin.userId(named: "simon", from: data) == "u-simon")
        #expect(try Jellyfin.userId(named: " Kind ", from: data) == "u-kind")
        #expect(try Jellyfin.userId(named: "anna", from: data) == nil)
    }

    @Test func apiKeyGoesInTheHeader() throws {
        let request = try #require(JellyfinClient.usersRequest(base: URL(string: "https://192.0.2.40:8096")!, apiKey: "key-9", deviceId: "dev-1"))
        #expect(request.url?.absoluteString == "https://192.0.2.40:8096/Users")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasSuffix(#", Token="key-9""#) == true)
    }
}
