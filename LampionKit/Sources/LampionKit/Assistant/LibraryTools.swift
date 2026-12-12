import Foundation

/// What the assistant may look up and start in the app.
public protocol AssistantLibrary: Sendable {
    func search(_ query: String, kind: LibraryTools.Kind) async -> [MediaItem]
    /// Episodes of followed podcasts not yet heard to the end, newest first.
    func newEpisodes() async -> [MediaItem]
    /// Music the person has been listening to, as material for today.
    func musicOfTheDay() async -> [MediaItem]
    func listeningState(of item: MediaItem) async -> ListeningState
    /// Plays the items in this order; albums and playlists play whole. Returns how many started.
    func play(_ items: [MediaItem], mode: LibraryTools.Mode) async -> Int
}

/// The tools Claude uses on the app's own library; items go to Claude as short IDs it hands back to play.
public actor LibraryTools: AssistantToolHandler {
    public enum Kind: String, CaseIterable, Sendable { case any, music, audiobook, podcast }
    public enum Mode: String, CaseIterable, Sendable { case now, next, last }

    static let listed = 25

    private let library: AssistantLibrary
    private var items: [String: MediaItem] = [:]
    private var ids: [String: String] = [:]

    public init(library: AssistantLibrary) {
        self.library = library
    }

    public nonisolated var definitions: [JSONValue] {
        [
            tool("search_library", "Searches the person's music, audiobooks and podcast episodes by title, artist, author or show.", [
                "query": ["type": "string", "description": "Words to look for."],
                "kind": ["type": "string", "enum": .array(Kind.allCases.map { .string($0.rawValue) }), "description": "What to search; any searches everything."]
            ]),
            tool("new_episodes", "Lists the newest episodes of the followed podcasts that are not yet heard to the end, newest first.", [:]),
            tool("music_of_the_day", "Lists music the person has listened to lately and plays often: material for today's music.", [:]),
            tool("play", "Plays items by the IDs other tools returned, in the order given. Albums and playlists play whole.", [
                "ids": ["type": "array", "items": ["type": "string"], "description": "IDs in playing order."],
                "mode": ["type": "string", "enum": .array(Mode.allCases.map { .string($0.rawValue) }), "description": "now replaces what plays, next puts them after the current item, last at the end of the queue."]
            ])
        ]
    }

    public func run(_ name: String, input: JSONValue) async -> AssistantToolResult {
        switch name {
        case "search_library":
            let query = input["query"]?.stringValue ?? ""
            let kind = input["kind"]?.stringValue.flatMap(Kind.init(rawValue:)) ?? .any
            return await listing(library.search(query, kind: kind), empty: "Nothing found for \(query).")
        case "new_episodes":
            return await listing(library.newEpisodes(), empty: "No new episodes.")
        case "music_of_the_day":
            return await listing(library.musicOfTheDay(), empty: "No music listened to lately.")
        case "play":
            guard case .array(let wanted)? = input["ids"] else { return AssistantToolResult("ids is missing.", isError: true) }
            let names = wanted.compactMap(\.stringValue)
            let unknown = names.filter { items[$0] == nil }
            guard unknown.isEmpty else { return AssistantToolResult("Unknown IDs: \(unknown.joined(separator: ", ")). Use IDs a tool returned.", isError: true) }
            let mode = input["mode"]?.stringValue.flatMap(Mode.init(rawValue:)) ?? .now
            let started = await library.play(names.compactMap { items[$0] }, mode: mode)
            return started > 0 ? AssistantToolResult("Started \(started) items.") : AssistantToolResult("Nothing could be played.", isError: true)
        default:
            return AssistantToolResult("No tool called \(name).", isError: true)
        }
    }

    private func listing(_ found: [MediaItem], empty: String) async -> AssistantToolResult {
        guard !found.isEmpty else { return AssistantToolResult(empty) }
        var lines: [String] = []
        for item in found.prefix(Self.listed) {
            lines.append(Self.line(id: register(item), item: item, state: await library.listeningState(of: item)))
        }
        return AssistantToolResult(lines.joined(separator: "\n"))
    }

    /// The same item keeps its ID through the conversation.
    private func register(_ item: MediaItem) -> String {
        if let id = ids[item.uri] { return id }
        let id = "i\(ids.count + 1)"
        ids[item.uri] = id
        items[id] = item
        return id
    }

    static func line(id: String, item: MediaItem, state: ListeningState) -> String {
        var parts = [id, item.mediaType.rawValue, item.name]
        if !item.subtitle.isEmpty { parts.append(item.subtitle) }
        if item.mediaType == .track, let album = item.album?.name, !album.isEmpty { parts.append(album) }
        if let released = item.released { parts.append(released.formatted(.iso8601.year().month().day())) }
        if let duration = item.duration, duration > 0 { parts.append("\(Int((duration / 60).rounded())) min") }
        switch state {
        case .finished: parts.append("heard")
        case .inProgress(let share): parts.append("\(Int(share * 100))% heard")
        case .unplayed: break
        }
        return parts.joined(separator: " · ")
    }

    private nonisolated func tool(_ name: String, _ description: String, _ properties: [String: JSONValue]) -> JSONValue {
        [
            "name": .string(name),
            "description": .string(description),
            "strict": true,
            "input_schema": [
                "type": "object",
                "properties": .object(properties),
                "required": .array(properties.keys.sorted().map { .string($0) }),
                "additionalProperties": false
            ]
        ]
    }
}
