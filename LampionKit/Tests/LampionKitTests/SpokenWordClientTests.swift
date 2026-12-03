import Foundation
import Testing
@testable import LampionKit

@Suite("Befehle für Hörbuch und Podcast")
struct SpokenWordClientTests {
    private let item = MediaItem(itemId: "2704", provider: "library", name: "Buch", uri: "library://audiobook/2704", mediaType: .audiobook)

    // Form der Kurzreferenz am 03.12.2026 gegen 2.10.15 geprüft: eine URI allein lehnt der Server ab.
    @Test func markPlayedSendsReference() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).markPlayed(item)
        #expect(sender.last?.command == "music/mark_played")
        #expect(sender.last?.args == [
            "media_item": ["item_id": "2704", "provider": "library", "name": "Buch", "media_type": "audiobook", "uri": "library://audiobook/2704"],
            "fully_played": true
        ])
    }

    @Test func markUnplayed() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).markUnplayed(item)
        #expect(sender.last?.command == "music/mark_unplayed")
        #expect(sender.last?.args["media_item"]?["uri"] == "library://audiobook/2704")
        #expect(sender.last?.args.count == 1)
    }

    @Test func sleepTimerCommands() async throws {
        let sender = RecordingSender(answer: 1_796_333_258.0369136)
        let client = MAClient(sender: sender)
        #expect(try await client.setSleepTimer(playerId: "p1", seconds: 300) == 1_796_333_258.0369136)
        #expect(sender.last?.command == "players/sleep_timer/set")
        #expect(sender.last?.args == ["player_id": "p1", "seconds": 300])
        #expect(try await client.sleepTimer(playerId: "p1") == 1_796_333_258.0369136)
        #expect(sender.last?.command == "players/sleep_timer/get")
        try await client.clearSleepTimer(playerId: "p1")
        #expect(sender.last?.command == "players/sleep_timer/clear")
        #expect(sender.last?.args == ["player_id": "p1"])
        #expect(try await MAClient(sender: RecordingSender()).sleepTimer(playerId: "p1") == nil)
    }

    @Test func playbackSpeed() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).setPlaybackSpeed(queueId: "q1", speed: 1.5)
        #expect(sender.last?.command == "player_queues/set_playback_speed")
        #expect(sender.last?.args == ["queue_id": "q1", "speed": 1.5])
    }

    @Test func fullItemAndShelfPage() async throws {
        let answer = try JSONDecoder().decode(JSONValue.self, from: fixture("audiobook_item"))
        let sender = RecordingSender(answer: answer)
        let loaded = try await MAClient(sender: sender).item(uri: "library://audiobook/1")
        #expect(sender.last?.command == "music/item_by_uri")
        #expect(sender.last?.args == ["uri": "library://audiobook/1"])
        #expect(loaded.details.chapters.count == 2)

        let list = RecordingSender(answer: [answer])
        let page = try await MAClient(sender: list).audiobooks(limit: 250, offset: 500)
        #expect(list.last?.command == "music/audiobooks/library_items")
        #expect(list.last?.args == ["limit": 250, "offset": 500, "order_by": "timestamp_added_desc"])
        #expect(page.count == 1)
    }
}
