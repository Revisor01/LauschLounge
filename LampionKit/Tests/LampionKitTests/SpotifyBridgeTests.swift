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
}
