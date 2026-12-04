import Foundation
import Testing
@testable import LampionKit

// Antwort von players/all am 04.12.2026 gegen 2.10.15 mitgeschnitten, IDs ersetzt.
@Suite("Lautsprecher gruppieren")
struct GroupingTests {
    @Test func readsWhoCanPlayAlong() throws {
        let players = try JSONDecoder().decode([Player].self, from: fixture("players_grouping"))
        #expect(players.count == 4)
        #expect(players[0].name == "Phoniebox2")
        #expect(players[0].canGroupWith == ["player2", "player3", "player4", "player5"])
        #expect(players[0].followers.isEmpty)
    }

    @Test func leaderIsNotItsOwnFollower() throws {
        var raw = try JSONSerialization.jsonObject(with: fixture("players_grouping")) as! [[String: Any]]
        raw[0]["group_members"] = ["player1", "player3", "player4"]
        let player = try JSONDecoder().decode([Player].self, from: JSONSerialization.data(withJSONObject: raw))[0]
        #expect(player.followers == ["player3", "player4"])
    }

    @Test func setMembersSendsBothLists() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).setGroupMembers(of: "player1", adding: ["player3"], removing: ["player4"])
        #expect(sender.last?.command == "players/cmd/set_members")
        #expect(sender.last?.args["target_player"] == .string("player1"))
        #expect(sender.last?.args["player_ids_to_add"] == .array([.string("player3")]))
        #expect(sender.last?.args["player_ids_to_remove"] == .array([.string("player4")]))
    }

    @Test func groupVolumeIsClamped() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).setGroupVolume(playerId: "player1", level: 140)
        #expect(sender.last?.command == "players/cmd/group_volume")
        #expect(sender.last?.args["volume_level"] == .number(100))
    }
}
