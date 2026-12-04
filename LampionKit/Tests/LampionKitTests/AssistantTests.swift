import Foundation
import Testing
@testable import LampionKit

/// Answers each request with the next scripted reply and keeps what was sent.
private final class ScriptedTransport: ClaudeTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [(JSONValue, Int)]
    private(set) var bodies: [JSONValue] = []
    private(set) var headers: [[String: String]] = []

    init(_ replies: [(JSONValue, Int)]) { self.replies = replies }

    func post(_ body: Data, headers: [String: String]) async throws -> (Data, Int) {
        let sent = try JSONDecoder().decode(JSONValue.self, from: body)
        let (reply, status) = lock.withLock {
            bodies.append(sent)
            self.headers.append(headers)
            return replies.removeFirst()
        }
        return (try JSONEncoder().encode(reply), status)
    }
}

private struct EchoTools: AssistantToolHandler {
    var definitions: [JSONValue] {
        [["name": "search_library", "description": "x", "input_schema": ["type": "object", "properties": [:]]],
         ["name": "play", "description": "y", "input_schema": ["type": "object", "properties": [:]]]]
    }

    func run(_ name: String, input: JSONValue) async -> AssistantToolResult {
        AssistantToolResult("\(name): \(input["query"]?.stringValue ?? "")")
    }
}

@Suite("Claude als Assistent")
struct ClaudeAssistantTests {
    let toolTurn: JSONValue = [
        "stop_reason": "tool_use",
        "content": [
            ["type": "thinking", "thinking": "", "signature": "sig"],
            ["type": "tool_use", "id": "toolu_1", "name": "search_library", "input": ["query": "Max Raabe"]]
        ]
    ]
    let finalTurn: JSONValue = ["stop_reason": "end_turn", "content": [["type": "text", "text": "Läuft in der Küche."]]]

    @Test func runsToolsAndReturnsAnswer() async throws {
        let transport = ScriptedTransport([(toolTurn, 200), (finalTurn, 200)])
        let assistant = ClaudeAssistant(key: "key", tools: EchoTools(), transport: transport)
        let answer = try await assistant.send("Spiel Max Raabe", situation: "Gewählt: Küche")
        #expect(answer == "Läuft in der Küche.")
        #expect(transport.bodies.count == 2)
        let second = try #require(transport.bodies.last)
        guard case .array(let messages)? = second["messages"] else { Issue.record("messages"); return }
        #expect(messages.count == 3)
        #expect(messages[0]["content"] == "Gewählt: Küche\n\nSpiel Max Raabe")
        // The answer with its thinking block goes back exactly as it came.
        #expect(messages[1] == ["role": "assistant", "content": toolTurn["content"]!])
        #expect(messages[2]["content"] == [["type": "tool_result", "tool_use_id": "toolu_1", "content": "search_library: Max Raabe", "is_error": false]])
        #expect(await assistant.messages.count == 4)
    }

    @Test func requestCarriesKeyModelAndCaching() async throws {
        let transport = ScriptedTransport([(finalTurn, 200)])
        _ = try await ClaudeAssistant(key: "sk-test", tools: EchoTools(), transport: transport).send("Hallo", situation: "")
        let headers = try #require(transport.headers.first)
        #expect(headers["x-api-key"] == "sk-test")
        #expect(headers["anthropic-version"] == "2026-10-21")
        #expect(headers["anthropic-beta"] == "server-side-fallback-2026-07-01")
        let body = try #require(transport.bodies.first)
        #expect(body["model"] == "claude-opus-5-5")
        #expect(body["output_config"] == ["effort": "low"])
        #expect(body["fallbacks"] == "default")
        #expect(body["thinking"] == nil)
        guard case .array(let system)? = body["system"], case .array(let tools)? = body["tools"] else { Issue.record("body"); return }
        #expect(system[0]["cache_control"] == ["type": "ephemeral"])
        #expect(tools[0]["cache_control"] == nil)
        #expect(tools[1]["cache_control"] == ["type": "ephemeral"])
    }

    @Test func rejectedKeyLeavesNoHalfTurn() async throws {
        let transport = ScriptedTransport([(["error": ["message": "invalid x-api-key"]], 401)])
        let assistant = ClaudeAssistant(key: "bad", tools: EchoTools(), transport: transport)
        await #expect(throws: ClaudeError.invalidKey) { try await assistant.send("Hallo", situation: "") }
        #expect(await assistant.messages.isEmpty)
    }

    @Test func refusalAndMissingKey() async throws {
        let refusing = ScriptedTransport([(["stop_reason": "refusal", "content": []], 200)])
        await #expect(throws: ClaudeError.refused) {
            try await ClaudeAssistant(key: "k", tools: EchoTools(), transport: refusing).send("x", situation: "")
        }
        let unused = ScriptedTransport([])
        await #expect(throws: ClaudeError.missingKey) {
            try await ClaudeAssistant(key: "", tools: EchoTools(), transport: unused).send("x", situation: "")
        }
        #expect(unused.bodies.isEmpty)
    }

    @Test func stopsAfterTooManySteps() async throws {
        let transport = ScriptedTransport(Array(repeating: (toolTurn, 200), count: ClaudeAssistant.maxSteps))
        await #expect(throws: ClaudeError.tooManySteps) {
            try await ClaudeAssistant(key: "k", tools: EchoTools(), transport: transport).send("x", situation: "")
        }
    }
}

/// Answers players/all with the recorded speakers and everything else with null.
private final class SpeakerSender: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var calls: [(String, [String: JSONValue])] = []
    let players: JSONValue

    init() throws { players = try JSONDecoder().decode(JSONValue.self, from: fixture("players_grouping")) }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        lock.withLock { calls.append((command, args)) }
        return command == "players/all" ? players : .null
    }

    var commands: [(String, [String: JSONValue])] { lock.withLock { calls.filter { $0.0 != "players/all" } } }
}

@Suite("Werkzeuge für Claude")
struct MusicAssistantToolsTests {
    @Test func findsSpeakersByNameOrChoice() throws {
        let players = try JSONDecoder().decode([Player].self, from: fixture("players_grouping"))
        #expect(try MusicAssistantTools.resolve("küche", in: players, chosen: nil).name == "Küche")
        #expect(try MusicAssistantTools.resolve("Ess", in: players, chosen: nil).name == "Esszimmer")
        #expect(try MusicAssistantTools.resolve(nil, in: players, chosen: "player4").name == "Küche")
        #expect(throws: MusicAssistantTools.ToolFailure.self) { try MusicAssistantTools.resolve("Bad", in: players, chosen: nil) }
        #expect(throws: MusicAssistantTools.ToolFailure.self) { try MusicAssistantTools.resolve(nil, in: players, chosen: nil) }
    }

    @Test func playsOnTheNamedSpeaker() async throws {
        let sender = try SpeakerSender()
        let tools = MusicAssistantTools(client: MAClient(sender: sender), chosenPlayerId: "player1")
        let result = await tools.run("play", input: ["uris": ["library://album/7"], "mode": "now", "speaker": "Küche"])
        #expect(result == AssistantToolResult("Started on Küche."))
        let play = try #require(sender.commands.last)
        #expect(play.0 == "player_queues/play_media")
        #expect(play.1["queue_id"] == "player4")
        #expect(play.1["option"] == "replace")
    }

    @Test func groupsAndReportsUnknownSpeakers() async throws {
        let sender = try SpeakerSender()
        let tools = MusicAssistantTools(client: MAClient(sender: sender), chosenPlayerId: "player1")
        let grouped = await tools.run("group_speakers", input: ["add": ["Küche", "Esszimmer"]])
        #expect(grouped.isError == false)
        #expect(sender.commands.last?.1["player_ids_to_add"] == ["player4", "player3"])
        let unknown = await tools.run("set_volume", input: ["level": 30, "speaker": "Bad"])
        #expect(unknown.isError)
        #expect(unknown.text.hasPrefix("No speaker called Bad."))
        #expect(await tools.run("dance", input: [:]).isError)
    }

    @Test func everyToolIsStrictAndClosed() {
        let tools = MusicAssistantTools(client: MAClient(sender: RecordingSender()), chosenPlayerId: nil)
        #expect(tools.definitions.count == 6)
        for definition in tools.definitions {
            #expect(definition["strict"] == true)
            #expect(definition["input_schema"]?["additionalProperties"] == false)
        }
    }
}
