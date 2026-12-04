import Foundation

/// What Claude may do on the server: search, play, control and group speakers.
public struct MusicAssistantTools: AssistantToolHandler {
    /// Asked on every call, because the app reconnects and the person changes speakers during a conversation.
    private let current: @Sendable () async -> (client: MAClient?, chosenPlayerId: String?)

    public init(current: @escaping @Sendable () async -> (client: MAClient?, chosenPlayerId: String?)) {
        self.current = current
    }

    public init(client: MAClient, chosenPlayerId: String?) {
        self.current = { (client, chosenPlayerId) }
    }

    public var definitions: [JSONValue] {
        let speaker: JSONValue = ["type": "string", "description": "Name or id of a speaker; leave out for the chosen speaker."]
        return [
            tool("search_library", "Searches every music source of the server, including audiobooks, podcasts and radio. Returns URIs to play.", [
                "query": ["type": "string", "description": "What to look for: artist, album, title, genre, mood or show."],
                "kind": ["type": "string", "enum": ["any", "artist", "album", "track", "playlist", "radio", "audiobook", "podcast"]]
            ], required: ["query"]),
            tool("play", "Plays one or more URIs from a search on a speaker.", [
                "uris": ["type": "array", "items": ["type": "string"], "description": "At least one URI from search_library."],
                "mode": ["type": "string", "enum": ["now", "next", "add", "radio"], "description": "now replaces the queue, next plays after the current item, add appends, radio starts an endless mix from the items."],
                "speaker": speaker
            ], required: ["uris", "mode"]),
            tool("list_speakers", "Lists the speakers with state, volume, what they play and which ones play together.", [:], required: []),
            tool("control", "Play, pause, skip or go back on a speaker.", [
                "action": ["type": "string", "enum": ["play", "pause", "next", "previous"]],
                "speaker": speaker
            ], required: ["action"]),
            tool("set_volume", "Sets the volume of a speaker, or of its whole group.", [
                "level": ["type": "integer", "description": "0 to 100."],
                "speaker": speaker,
                "whole_group": ["type": "boolean", "description": "True sets the group led by this speaker."]
            ], required: ["level"]),
            tool("group_speakers", "Lets speakers play along with a leading speaker in sync, or stop doing so.", [
                "leader": speaker,
                "add": ["type": "array", "items": ["type": "string"]],
                "remove": ["type": "array", "items": ["type": "string"]]
            ], required: [])
        ]
    }

    private func tool(_ name: String, _ description: String, _ properties: [String: JSONValue], required: [String]) -> JSONValue {
        [
            "name": .string(name),
            "description": .string(description),
            "strict": true,
            "input_schema": [
                "type": "object",
                "properties": .object(properties),
                "required": .array(required.map { .string($0) }),
                "additionalProperties": false
            ]
        ]
    }

    public func run(_ name: String, input: JSONValue) async -> AssistantToolResult {
        let (client, chosen) = await current()
        guard let client else { return AssistantToolResult(MAError.notConnected.localizedDescription, isError: true) }
        let call = Call(client: client, chosenPlayerId: chosen)
        do {
            switch name {
            case "search_library": return try await call.search(input)
            case "play": return try await call.play(input)
            case "list_speakers": return try await call.listSpeakers()
            case "control": return try await call.control(input)
            case "set_volume": return try await call.setVolume(input)
            case "group_speakers": return try await call.group(input)
            default: return AssistantToolResult("Unknown tool \(name).", isError: true)
            }
        } catch let failure as ToolFailure {
            return AssistantToolResult(failure.message, isError: true)
        } catch {
            return AssistantToolResult(error.localizedDescription, isError: true)
        }
    }

    struct ToolFailure: Error {
        let message: String
    }

    static func describe(_ item: MediaItem) -> String {
        var parts = [item.mediaType.rawValue, item.uri, item.name]
        let by = item.mediaType == .audiobook ? item.authors.joined(separator: ", ") : item.subtitle
        if !by.isEmpty { parts.append("by \(by)") }
        if let year = item.year { parts.append(String(year)) }
        return parts.joined(separator: " | ")
    }
}

/// One tool call against the connection of that moment.
private struct Call {
    typealias ToolFailure = MusicAssistantTools.ToolFailure
    let client: MAClient
    let chosenPlayerId: String?

    func search(_ input: JSONValue) async throws -> AssistantToolResult {
        guard let query = input["query"]?.stringValue, !query.isEmpty else { throw ToolFailure(message: "query is empty.") }
        let kind = input["kind"]?.stringValue ?? "any"
        let results = try await client.search(query, limit: 8)
        let groups: [(String, [MediaItem])] = [
            ("artist", results.artists), ("album", results.albums), ("track", results.tracks), ("playlist", results.playlists),
            ("radio", results.radio), ("audiobook", results.audiobooks), ("podcast", results.podcasts)
        ]
        let lines = groups.filter { kind == "any" || $0.0 == kind }.flatMap { _, items in items.prefix(8).map(MusicAssistantTools.describe) }
        return AssistantToolResult(lines.isEmpty ? "Nothing found for \(query)." : lines.joined(separator: "\n"))
    }

    func play(_ input: JSONValue) async throws -> AssistantToolResult {
        guard case .array(let values)? = input["uris"] else { throw ToolFailure(message: "uris is missing.") }
        let uris = values.compactMap(\.stringValue)
        guard !uris.isEmpty else { throw ToolFailure(message: "uris is empty.") }
        let player = try await speaker(input["speaker"]?.stringValue)
        switch input["mode"]?.stringValue ?? "now" {
        case "radio": try await client.playRadio(uris: uris, queueId: player.queueId)
        case "next": try await client.play(uris: uris, queueId: player.queueId, option: .next)
        case "add": try await client.play(uris: uris, queueId: player.queueId, option: .add)
        default: try await client.play(uris: uris, queueId: player.queueId, option: .replace)
        }
        return AssistantToolResult("Started on \(player.name).")
    }

    func listSpeakers() async throws -> AssistantToolResult {
        let players = try await client.players().filter { $0.enabled && !$0.hidden }
        let names = Dictionary(players.map { ($0.playerId, $0.name) }, uniquingKeysWith: { first, _ in first })
        let lines = players.map { player in
            var parts = [player.name, "id \(player.playerId)", player.available ? player.playbackState.rawValue : "unavailable"]
            if let level = player.volumeLevel { parts.append("volume \(level)") }
            if player.playerId == chosenPlayerId { parts.append("chosen in the app") }
            if let title = player.currentMedia?.title { parts.append("playing \(title)") }
            if !player.followers.isEmpty { parts.append("leads " + player.followers.map { names[$0] ?? $0 }.joined(separator: ", ")) }
            if let leader = player.syncedTo { parts.append("plays along with \(names[leader] ?? leader)") }
            return parts.joined(separator: " | ")
        }
        return AssistantToolResult(lines.joined(separator: "\n"))
    }

    func control(_ input: JSONValue) async throws -> AssistantToolResult {
        let player = try await speaker(input["speaker"]?.stringValue)
        let command: MAClient.QueueCommand = switch input["action"]?.stringValue {
        case "pause": .pause
        case "next": .next
        case "previous": .previous
        default: .play
        }
        try await client.queue(command, queueId: player.queueId)
        return AssistantToolResult("\(command.rawValue) on \(player.name).")
    }

    func setVolume(_ input: JSONValue) async throws -> AssistantToolResult {
        guard case .number(let raw)? = input["level"] else { throw ToolFailure(message: "level is missing.") }
        let level = max(0, min(100, Int(raw.rounded())))
        let player = try await speaker(input["speaker"]?.stringValue)
        if input["whole_group"]?.isTruthy == true {
            try await client.setGroupVolume(playerId: player.playerId, level: level)
        } else {
            try await client.setVolume(playerId: player.playerId, level: level)
        }
        return AssistantToolResult("Volume of \(player.name) is \(level).")
    }

    func group(_ input: JSONValue) async throws -> AssistantToolResult {
        let players = try await client.players()
        let leader = try MusicAssistantTools.resolve(input["leader"]?.stringValue, in: players, chosen: chosenPlayerId)
        func ids(_ key: String) throws -> [String] {
            guard case .array(let values)? = input[key] else { return [] }
            return try values.compactMap(\.stringValue).map { try MusicAssistantTools.resolve($0, in: players, chosen: nil).playerId }
        }
        let adding = try ids("add").filter { $0 != leader.playerId }
        let removing = try ids("remove")
        guard !adding.isEmpty || !removing.isEmpty else { throw ToolFailure(message: "Name speakers to add or remove.") }
        try await client.setGroupMembers(of: leader.playerId, adding: adding, removing: removing)
        return AssistantToolResult("Group of \(leader.name) changed.")
    }

    private func speaker(_ name: String?) async throws -> Player {
        try MusicAssistantTools.resolve(name, in: try await client.players(), chosen: chosenPlayerId)
    }
}

extension MusicAssistantTools {
    /// Finds a speaker by id, by exact name, then by part of its name; without a name the chosen one.
    static func resolve(_ name: String?, in players: [Player], chosen: String?) throws -> Player {
        let wanted = name?.trimmingCharacters(in: .whitespaces) ?? ""
        let candidates = players.filter { $0.enabled && !$0.hidden }
        if wanted.isEmpty {
            if let chosen, let player = candidates.first(where: { $0.playerId == chosen }) { return player }
            throw ToolFailure(message: "No speaker is chosen in the app; name one.")
        }
        if let player = candidates.first(where: { $0.playerId == wanted })
            ?? candidates.first(where: { $0.name.localizedCaseInsensitiveCompare(wanted) == .orderedSame }) {
            return player
        }
        let partial = candidates.filter { $0.name.localizedCaseInsensitiveContains(wanted) || wanted.localizedCaseInsensitiveContains($0.name) }
        if partial.count == 1 { return partial[0] }
        let names = candidates.map(\.name).joined(separator: ", ")
        throw ToolFailure(message: partial.isEmpty ? "No speaker called \(wanted). Speakers: \(names)." : "\(wanted) fits several speakers: \(partial.map(\.name).joined(separator: ", ")).")
    }
}
