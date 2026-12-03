import Foundation
import Testing
@testable import LampionKit

/// Records commands and answers with a fixed value.
final class RecordingSender: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, [String: JSONValue])] = []
    let answer: JSONValue

    init(answer: JSONValue = .null) { self.answer = answer }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        lock.withLock { calls.append((command, args)) }
        return answer
    }

    var last: (command: String, args: [String: JSONValue])? {
        lock.withLock { calls.last.map { ($0.0, $0.1) } }
    }
}

@Suite("Befehle")
struct ClientTests {
    @Test func playSingleUri() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).play(uris: ["library://album/1"], queueId: "q1", option: .replace)
        #expect(sender.last?.command == "player_queues/play_media")
        #expect(sender.last?.args == ["queue_id": "q1", "media": "library://album/1", "option": "replace"])
    }

    @Test func playSeveralUrisAsList() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).play(uris: ["a://t/1", "a://t/2"], queueId: "q1", option: .add)
        #expect(sender.last?.args["media"] == ["a://t/1", "a://t/2"])
        #expect(sender.last?.args["option"] == "add")
    }

    @Test func libraryPageArguments() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).library(.albums, search: "bach", favoritesOnly: true, limit: 50, offset: 100)
        #expect(sender.last?.command == "music/albums/library_items")
        #expect(sender.last?.args == ["limit": 50, "offset": 100, "order_by": "sort_name", "search": "bach", "favorite": true])
    }

    @Test func libraryWithoutSearchSendsNoSearch() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).library(.radios)
        #expect(sender.last?.command == "music/radios/library_items")
        #expect(sender.last?.args["search"] == nil)
        #expect(sender.last?.args["favorite"] == nil)
    }

    @Test func mediaListAcceptsPagedWrapper() async throws {
        let item: JSONValue = ["item_id": "1", "provider": "library", "name": "A", "media_type": "album"]
        let sender = RecordingSender(answer: ["items": [item], "total": 1])
        let items = try await MAClient(sender: sender).library(.albums)
        #expect(items.map(\.name) == ["A"])
    }

    @Test func albumTracksUseProviderArgument() async throws {
        let sender = RecordingSender(answer: [])
        let album = MediaItem(itemId: "77", provider: "plex--y", name: "X", uri: "plex--y://album/77", mediaType: .album)
        _ = try await MAClient(sender: sender).albumTracks(album)
        #expect(sender.last?.command == "music/albums/album_tracks")
        #expect(sender.last?.args == ["item_id": "77", "provider_instance_id_or_domain": "plex--y"])
    }

    @Test func volumeIsClamped() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).setVolume(playerId: "p", level: 140)
        #expect(sender.last?.args["volume_level"] == 100)
        try await MAClient(sender: sender).setVolume(playerId: "p", level: -3)
        #expect(sender.last?.args["volume_level"] == 0)
    }

    @Test func transportGoesToQueue() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).queue(.playPause, queueId: "q9")
        #expect(sender.last?.command == "player_queues/play_pause")
        #expect(sender.last?.args == ["queue_id": "q9"])
    }

    @Test func repeatSendsRawMode() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).setRepeat(queueId: "q", mode: .one)
        #expect(sender.last?.args["repeat_mode"] == "one")
    }

    @Test func playersRejectNonList() async throws {
        let sender = RecordingSender(answer: ["oops": true])
        await #expect(throws: MAError.unexpectedResponse) {
            _ = try await MAClient(sender: sender).players()
        }
    }

    @Test func snapshotIgnoresPositionForVisibleChanges() {
        let a = NowPlayingSnapshot(playerId: "p", queueId: "q", playerName: "Küche", title: "T", subtitle: "S", state: .playing, elapsed: 1)
        var b = a
        b.elapsed = 50
        #expect(a.differsVisibly(from: b) == false)
        b.state = .paused
        #expect(a.differsVisibly(from: b))
        #expect(a.differsVisibly(from: nil))
    }
}
