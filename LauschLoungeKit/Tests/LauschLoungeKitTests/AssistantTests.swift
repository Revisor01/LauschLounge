import Foundation
import Testing
@testable import LauschLoungeKit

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
        _ = try await ClaudeAssistant(key: "sk-test", model: .opus, tools: EchoTools(), transport: transport).send("Hallo", situation: "")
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


@Suite("Claude-Modelle")
struct ClaudeModelTests {
    let finalTurn: JSONValue = ["stop_reason": "end_turn", "content": [["type": "text", "text": "Ok."]]]

    @Test func chosenModelGoesOut() async throws {
        let transport = ScriptedTransport([(finalTurn, 200)])
        _ = try await ClaudeAssistant(key: "k", model: .sonnet, tools: EchoTools(), transport: transport).send("x", situation: "")
        #expect(transport.bodies.first?["model"] == "claude-sonnet-5-5")
        #expect(transport.bodies.first?["fallbacks"] == "default")
    }

    // Haiku kennt keinen Rückfall; Feld und Beta-Kopf würden abgelehnt.
    @Test func haikuGoesWithoutFallback() async throws {
        let transport = ScriptedTransport([(finalTurn, 200)])
        _ = try await ClaudeAssistant(key: "k", model: .haiku, tools: EchoTools(), transport: transport).send("x", situation: "")
        #expect(transport.bodies.first?["model"] == "claude-haiku-5-5")
        #expect(transport.bodies.first?["fallbacks"] == nil)
        #expect(transport.headers.first?["anthropic-beta"] == nil)
    }

    @Test func unknownStoredModelFallsBackToTheDefault() {
        #expect(ClaudeModel(stored: "claude-gone-1") == .haiku)
        #expect(ClaudeModel(stored: "claude-haiku-5-5") == .haiku)
    }
}

/// Holds a few items and records what was played.
private actor FakeLibrary: AssistantLibrary {
    let song = MediaItem(itemId: "1", provider: "plex", name: "Kein Schwein ruft mich an", uri: "plex://track/1", mediaType: .track)
    let episode = MediaItem(itemId: "2", provider: "feed", name: "Folge 506", uri: "feed://episode/2", mediaType: .podcastEpisode)
    let album = MediaItem(itemId: "4", provider: "plex", name: "Bel Ami", uri: "plex://album/4", mediaType: .album)
    private(set) var played: [([String], LibraryTools.Mode)] = []
    private(set) var askedMoods: [([String], String?)] = []
    static let who = ItemReference(itemId: "7", provider: "plex", name: "The Who", uri: "plex://artist/7", mediaType: .artist)
    let whoA = MediaItem(itemId: "8", provider: "plex", name: "Baba O'Riley", uri: "plex://track/8", mediaType: .track, artists: [FakeLibrary.who])
    let whoB = MediaItem(itemId: "9", provider: "plex", name: "My Generation", uri: "plex://track/9", mediaType: .track, artists: [FakeLibrary.who])
    let rock = MediaItem(itemId: "5", provider: "plex", name: "Satisfaction", uri: "plex://track/5", mediaType: .track, details: ItemDetails(genres: ["Pop/Rock"]))

    func search(_ query: String, kind: LibraryTools.Kind) async -> [MediaItem] {
        switch query {
        case "Raabe": [song]
        case "Bel Ami": [album]
        case "Max Raabe Kein Schwein ruft mich an": [album, song]
        default: []
        }
    }
    func newEpisodes() async -> [MediaItem] { [episode] }
    func musicOfTheDay() async -> [MediaItem] { [song] }
    func listeningState(of item: MediaItem) async -> ListeningState { item == episode ? .inProgress(0.4) : .unplayed }
    func overview() async -> LibraryTools.Overview { LibraryTools.Overview(genres: ["Pop/Rock", "R&B"], moods: ["Energetic", "Uplifting"]) }
    func tracks(moods: [String], genre: String?, limit: Int) async -> [MediaItem] {
        askedMoods.append((moods, genre))
        guard moods.contains("Energetic") else { return [] }
        return limit > 50 ? [rock, whoA, whoB, rock] : [rock]
    }
    func similar(to item: MediaItem) async -> [MediaItem] { item == rock ? [song] : [] }
    func journey(from start: MediaItem, to end: MediaItem) async -> [MediaItem] { [start, episode, end] }
    func tracks(of item: MediaItem) async -> [MediaItem] { item == album ? [song, MediaItem(itemId: "3", provider: "plex", name: "Bel Ami", uri: "plex://track/3", mediaType: .track)] : [] }
    func play(_ items: [MediaItem], mode: LibraryTools.Mode) async -> Int {
        played.append((items.map(\.uri), mode))
        return items.count
    }
}

@Suite("Werkzeuge für Claude")
struct LibraryToolsTests {
    @Test func listsItemsWithShortIDsAndPlaysThemInOrder() async throws {
        let library = FakeLibrary()
        let tools = LibraryTools(library: library)
        let found = await tools.run("search_library", input: ["query": "Raabe", "kind": "music"])
        #expect(found.text == "i1 · track · Kein Schwein ruft mich an")
        let fresh = await tools.run("new_episodes", input: [:])
        #expect(fresh.text == "i2 · podcast_episode · Folge 506 · 40% heard")
        // Dasselbe Stück behält seine Kennung.
        #expect(await tools.run("music_of_the_day", input: [:]).text.hasPrefix("i1 ·"))
        let result = await tools.run("play", input: ["ids": ["i2", "i1"], "mode": "next"])
        #expect(result == AssistantToolResult("Started 2 items."))
        let played = try #require(await library.played.first)
        #expect(played.0 == ["feed://episode/2", "plex://track/1"])
        #expect(played.1 == .next)
    }

    // Für eine Playlist wählt Claude einzelne Titel aus einem Album, statt das ganze Album zu spielen.
    @Test func listsTracksOfAnAlbumToPickFrom() async {
        let tools = LibraryTools(library: FakeLibrary())
        #expect(await tools.run("search_library", input: ["query": "Bel Ami", "kind": "music"]).text == "i1 · album · Bel Ami")
        #expect(await tools.run("list_tracks", input: ["id": "i1"]).text == "i2 · track · Kein Schwein ruft mich an\ni3 · track · Bel Ami")
        #expect(await tools.run("list_tracks", input: ["id": "i7"]).isError)
    }

    // Podcasts gehören nur in eine Playlist, wenn die Person sie verlangt; der feste Systemtext schiebt sie nicht hinein.
    @Test func systemPromptAddsNothingUnasked() {
        #expect(!ClaudeAssistant.system.contains("mix the current podcast episodes"))
        #expect(ClaudeAssistant.system.contains("add nothing unasked: a music playlist holds only music"))
        #expect(ClaudeAssistant.system.contains("single tracks"))
    }

    // Stimmigkeit über Stimmungen und Klangnähe, nicht über BPM: Plex liefert keine BPM.
    @Test func findsTracksByMoodAndSoundAlike() async {
        let library = FakeLibrary()
        let tools = LibraryTools(library: library)
        #expect(await tools.run("library_overview", input: [:]).text == "Genres: Pop/Rock, R&B\nMoods: Energetic, Uplifting")
        let energetic = await tools.run("tracks_by_mood", input: ["moods": ["Energetic"], "genre": ""])
        #expect(energetic.text == "i1 · track · Satisfaction · Pop/Rock")
        #expect(await library.askedMoods.first?.1 == nil)
        _ = await tools.run("tracks_by_mood", input: ["moods": ["Uplifting"], "genre": "Pop/Rock"])
        #expect(await library.askedMoods.last?.1 == "Pop/Rock")
        #expect(await tools.run("similar_tracks", input: ["id": "i1"]).text == "i2 · track · Kein Schwein ruft mich an")
        #expect(await tools.run("tracks_by_mood", input: ["moods": ["Sleepy"], "genre": ""]).text == "No tracks with these moods. Use names from library_overview.")
    }

    // Genrewechsel wie ein DJ: Plex rechnet den Weg im Klang von einem Titel zum anderen.
    @Test func walksASonicJourneyBetweenTwoTracks() async {
        let tools = LibraryTools(library: FakeLibrary())
        _ = await tools.run("tracks_by_mood", input: ["moods": ["Energetic"], "genre": ""])
        _ = await tools.run("search_library", input: ["query": "Raabe", "kind": "music"])
        let path = await tools.run("sonic_journey", input: ["from_id": "i1", "to_id": "i2"])
        #expect(path.text == "i1 · track · Satisfaction · Pop/Rock\ni3 · podcast_episode · Folge 506 · 40% heard\ni2 · track · Kein Schwein ruft mich an")
        #expect(await tools.run("sonic_journey", input: ["from_id": "i1", "to_id": "i9"]).isError)
    }

    // Haiku ist günstig und reicht zum Zusammenstellen; wer mehr will, wählt um.
    @Test func haikuIsTheDefault() {
        #expect(ClaudeModel(stored: nil) == .haiku)
    }

    // Claude plant aus eigenem Musikwissen und prüft die Wunschliste in einem Schritt gegen die Bibliothek.
    @Test func checksAWishListAgainstTheLibrary() async {
        let tools = LibraryTools(library: FakeLibrary())
        let result = await tools.run("find_tracks", input: ["tracks": [
            ["artist": "Max Raabe", "title": "Kein Schwein ruft mich an"],
            ["artist": "The Kinks", "title": "Lola"]
        ]])
        #expect(result.text == "Max Raabe – Kein Schwein ruft mich an: i1 · track · Kein Schwein ruft mich an\nThe Kinks – Lola: not in the library")
    }

    // Erst die Künstler zur Stimmung, nach Zahl passender Titel; ihre IDs führen zu list_tracks.
    @Test func namesTheArtistsOfAMood() async {
        let tools = LibraryTools(library: FakeLibrary())
        let artists = await tools.run("artists_by_mood", input: ["moods": ["Energetic", "Uplifting"], "genre": ""])
        // Titel ohne Künstlerangabe zählen nicht.
        #expect(artists.text == "i1 · artist · The Who · 2 tracks")
        #expect(await tools.run("artists_by_mood", input: ["moods": ["Sleepy"], "genre": ""]).text == "No tracks with these moods. Use names from library_overview.")
    }

    // Haiku reihte vier Titel der Toten Hosen, dann sechs der Beatsteaks; ein Set wechselt die Künstler:innen.
    @Test func spreadsArtistsSoNoneRepeatsInARow() {
        func track(_ id: String, _ artist: String) -> MediaItem {
            MediaItem(itemId: id, provider: "plex", name: id, uri: "plex://track/\(id)", mediaType: .track,
                      artists: [ItemReference(itemId: artist, provider: "plex", name: artist, uri: "plex://artist/\(artist)", mediaType: .artist)])
        }
        let set = [track("h1", "Hosen"), track("h2", "Hosen"), track("h3", "Hosen"), track("b1", "Steaks"), track("b2", "Steaks"), track("b3", "Steaks"), track("t1", "Topf")]
        #expect(LibraryTools.spread(set).map(\.itemId) == ["h1", "b1", "h2", "b2", "h3", "b3", "t1"])
        let mixed = [track("a", "A"), track("b", "B"), track("c", "A")]
        #expect(LibraryTools.spread(mixed).map(\.itemId) == ["a", "b", "c"])
        let album = MediaItem(itemId: "x", provider: "plex", name: "x", uri: "plex://album/x", mediaType: .album)
        #expect(LibraryTools.spread([album, track("h1", "Hosen"), track("h2", "Hosen")]).map(\.itemId) == ["x", "h1", "h2"])
    }

    @Test func refusesIDsNoToolReturned() async {
        let library = FakeLibrary()
        let tools = LibraryTools(library: library)
        let result = await tools.run("play", input: ["ids": ["i9"], "mode": "now"])
        #expect(result.isError)
        #expect(result.text == "Unknown IDs: i9. Use IDs a tool returned.")
        #expect(await library.played.isEmpty)
        #expect(await tools.run("dance", input: [:]).isError)
        #expect(await tools.run("search_library", input: ["query": "Bach", "kind": "any"]).text == "Nothing found for Bach.")
    }

    @Test func everyToolIsStrictAndClosed() {
        let tools = LibraryTools(library: FakeLibrary())
        #expect(tools.definitions.count == 11)
        for definition in tools.definitions {
            #expect(definition["strict"] == true)
            #expect(definition["input_schema"]?["additionalProperties"] == false)
        }
    }

    // Ohne Zustimmung des Profils geht keine Anfrage an Anthropic.
    @Test func consentIsAskedOncePerProfile() throws {
        let name = "consent-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ClaudeConsent.isGiven(in: defaults) == false)
        ClaudeConsent.give(in: defaults)
        #expect(ClaudeConsent.isGiven(in: defaults))
        // Eine frühere Fassung der Frage zählt nicht, wenn sich ändert, was gesendet wird.
        defaults.set(ClaudeConsent.version - 1, forKey: ClaudeConsent.key)
        #expect(ClaudeConsent.isGiven(in: defaults) == false)
    }
}
