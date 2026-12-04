import Foundation
import Testing
@testable import LampionKit

struct SpotifyBridgeTests {
    private let bridge = SpotifyBridge(base: URL(string: "https://bridge.example/")!, key: "geheim")

    private func body(_ request: URLRequest) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: try #require(request.httpBody))
    }

    @Test func streamCarriesTheKey() {
        #expect(bridge.streamURL.absoluteString == "https://bridge.example/stream?token=geheim")
    }

    @Test func statusAsksWithTheKeyInTheHeader() {
        let request = bridge.statusRequest()
        #expect(request.url?.absoluteString == "https://bridge.example/api/status")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
    }

    @Test func playStartsAContextAtATrack() throws {
        let request = bridge.request(.play(uri: "spotify:album:1", skipTo: "spotify:track:2", positionMs: 0))
        #expect(request.url?.path() == "/api/player/play")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(try body(request) == ["uri": .string("spotify:album:1"), "skip_to_uri": .string("spotify:track:2")])
    }

    @Test func playFromAPosition() throws {
        let request = bridge.request(.play(uri: "spotify:track:2", skipTo: nil, positionMs: 61000))
        #expect(try body(request) == ["uri": .string("spotify:track:2"), "position": .number(61000)])
        #expect(String(data: try #require(request.httpBody), encoding: .utf8) == #"{"position":61000,"uri":"spotify:track:2"}"#)
    }

    @Test func transportPaths() {
        #expect(bridge.request(.pause).url?.path() == "/api/player/pause")
        #expect(bridge.request(.resume).url?.path() == "/api/player/resume")
        #expect(bridge.request(.next).url?.path() == "/api/player/next")
        #expect(bridge.request(.previous).url?.path() == "/api/player/prev")
        #expect(bridge.request(.pause).httpMethod == "POST")
    }

    @Test func seekNeverGoesNegative() throws {
        #expect(try body(bridge.request(.seek(positionMs: -500))) == ["position": .number(0)])
        #expect(try body(bridge.request(.seek(positionMs: 90000))) == ["position": .number(90000)])
    }

    @Test func modes() throws {
        #expect(try body(bridge.request(.shuffle(true))) == ["shuffle_context": .bool(true)])
        #expect(bridge.request(.repeatTrack(false)).url?.path() == "/api/player/repeat_track")
        #expect(try body(bridge.request(.repeatContext(true))) == ["repeat_context": .bool(true)])
    }

    @Test func statusBecomesAPlaybackState() throws {
        let status = try SpotifyBridge.decodeStatus(try fixture("bridge_status"))
        #expect(status.deviceName == "Lampion")
        let state = try #require(SpotifyBridge.playbackState(status))
        #expect(state.isPlaying)
        #expect(state.progressMs == 61000)
        #expect(state.repeatMode == .all)
        #expect(state.shuffle == false)
        let item = try #require(state.item)
        #expect(item.uri == "spotify:track:4cOdK2wGLETKBW3PvgPWqT")
        #expect(item.itemId == "4cOdK2wGLETKBW3PvgPWqT")
        #expect(item.provider == "spotify")
        #expect(item.name == "Never Gonna Give You Up")
        #expect(item.duration == 213.573)
        #expect(item.artists.map(\.name) == ["Rick Astley"])
        #expect(item.artists.first?.itemId == "0gxyHStUsqpMadRV0Di1Qt")
        #expect(item.album?.name == "Whenever You Need Somebody")
        #expect(item.album?.itemId == "4uLU6hMCjMI75M1A2tKUQC")
        #expect(item.thumb?.path == "https://i.scdn.co/image/ab67616d0000b273example")
    }

    @Test func stoppedMeansNothingPlays() throws {
        let status = try SpotifyBridge.decodeStatus(try fixture("bridge_status_stopped"))
        #expect(status.stopped)
        #expect(SpotifyBridge.playbackState(status) == nil)
    }

    @Test func libraryAsksPageByPage() throws {
        let request = bridge.libraryRequest(.playlists, offset: 50, limit: 25)
        let url = try #require(request.url?.absoluteString)
        #expect(url == "https://bridge.example/api/library/playlists?offset=50&limit=25")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
    }

    @Test func savedAlbumsBecomeAlbums() throws {
        let page = try SpotifyBridge.page(try fixture("bridge_library_albums"), library: .albums)
        #expect(page.total == 19)
        #expect(page.offset == 0)
        #expect(page.nextOffset == 2)
        #expect(page.hasMore)
        let album = try #require(page.items.first)
        #expect(album.mediaType == .album)
        #expect(album.itemId == "1spdqLmSmZvXSDUzppPwIr")
        #expect(album.uri == "spotify:album:1spdqLmSmZvXSDUzppPwIr")
        #expect(album.name == "Christmas Calling")
        #expect(album.artists.map(\.name) == ["Rea Garvey"])
        #expect(album.year == 2026)
        #expect(album.thumb?.path == "https://i.scdn.co/image/ab67616d00001e02e8e51a69a74db673e231e689")
        #expect(album.provider == "spotify")
    }

    @Test func playlistFoldersAreLeftOut() throws {
        let page = try SpotifyBridge.page(try fixture("bridge_library_playlists"), library: .playlists)
        #expect(page.items.map(\.name) == ["Sonntagsmusik", "Ruhige Lieder"])
        #expect(page.items.allSatisfy { $0.mediaType == .playlist })
        #expect(page.total == 86)
        #expect(page.nextOffset == 3)
    }

    @Test func lastPageHasNoMore() throws {
        let data = Data(#"{"items":[{"name":"A","uri":"spotify:artist:abc"}],"offset":9,"total":10}"#.utf8)
        let page = try SpotifyBridge.page(data, library: .artists)
        #expect(page.items.first?.mediaType == .artist)
        #expect(page.items.first?.itemId == "abc")
        #expect(page.hasMore == false)
    }

    @Test func contextTracksInOrder() throws {
        let result = try SpotifyBridge.contextTracks(try fixture("bridge_context_tracks"))
        #expect(result.ready)
        #expect(result.tracks.count == 5)
        let first = try #require(result.tracks.first)
        #expect(first.uri == "spotify:track:7q3kkfAVpmcZ8g6JUThi3o")
        #expect(first.duration == 547.983)
        #expect(first.trackNumber == 1)
        #expect(first.discNumber == 1)
        #expect(first.album?.name == "Kind Of Blue")
        #expect(first.artists.count == 4)
        #expect(first.artists.first?.itemId == "0kbYTNQb4Pb1rPbbaF0pT4")
    }

    @Test func contextNotReadyYet() throws {
        let data = Data(#"{"cached":0,"length":12,"ready":false,"tracks":[],"uri":"spotify:collection:tracks"}"#.utf8)
        let result = try SpotifyBridge.contextTracks(data)
        #expect(result.ready == false)
        #expect(result.tracks.isEmpty)
    }

    @Test func contextRequestCarriesTheURI() throws {
        let url = try #require(bridge.contextTracksRequest(uri: "spotify:collection:tracks").url?.absoluteString)
        #expect(url == "https://bridge.example/api/context/tracks?uri=spotify:collection:tracks")
    }

    @Test func addToQueue() throws {
        let request = bridge.request(.addToQueue(uri: "spotify:track:abc"))
        #expect(request.url?.path == "/api/player/add_to_queue")
        #expect(request.httpMethod == "POST")
        #expect(try body(request) == ["uri": .string("spotify:track:abc")])
    }

    @Test func searchAsksByKind() throws {
        let url = try #require(bridge.searchRequest("albums", query: "Kind of Blue", limit: 5).url?.absoluteString)
        #expect(url == "https://bridge.example/api/search/albums?q=Kind%20of%20Blue&limit=5")
    }

    @Test func searchedTracksHaveNoPosition() throws {
        let tracks = try SpotifyBridge.searchTracks(try fixture("bridge_search_tracks"))
        #expect(tracks.count == 2)
        let first = try #require(tracks.first)
        #expect(first.uri == "spotify:track:1YbnBYmic26L9xPLwEsF4n")
        #expect(first.mediaType == .track)
        #expect(first.duration == 78.667)
        #expect(first.album?.name == "Kind of Blue")
        #expect(first.artists.map(\.name) == ["The New York Jazz Trio"])
    }
}
