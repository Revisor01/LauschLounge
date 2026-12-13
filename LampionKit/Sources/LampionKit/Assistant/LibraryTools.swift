import Foundation

/// What the assistant may look up and start in the app.
public protocol AssistantLibrary: Sendable {
    func search(_ query: String, kind: LibraryTools.Kind) async -> [MediaItem]
    /// Episodes of followed podcasts not yet heard to the end, newest first.
    func newEpisodes() async -> [MediaItem]
    /// Music the person has been listening to, as material for today.
    func musicOfTheDay() async -> [MediaItem]
    func listeningState(of item: MediaItem) async -> ListeningState
    /// The genres and moods the music carries.
    func overview() async -> LibraryTools.Overview
    /// Tracks with any of the moods, within the genre if given, shuffled, up to the limit.
    func tracks(moods: [String], genre: String?, limit: Int) async -> [MediaItem]
    /// Tracks that sound like this one, nearest first.
    func similar(to item: MediaItem) async -> [MediaItem]
    /// Tracks moving step by step in sound from one track to another, both included.
    func journey(from start: MediaItem, to end: MediaItem) async -> [MediaItem]
    /// The tracks of an album or playlist, or an artist's most played.
    func tracks(of item: MediaItem) async -> [MediaItem]
    /// Plays the items in this order; albums and playlists play whole. Returns how many started.
    func play(_ items: [MediaItem], mode: LibraryTools.Mode) async -> Int
}

/// The tools Claude uses on the app's own library; items go to Claude as short IDs it hands back to play.
public actor LibraryTools: AssistantToolHandler {
    public enum Kind: String, CaseIterable, Sendable { case any, music, audiobook, podcast }
    public enum Mode: String, CaseIterable, Sendable { case now, next, last }

    public struct Overview: Sendable, Equatable {
        public let genres: [String]
        public let moods: [String]

        public init(genres: [String], moods: [String]) {
            self.genres = genres
            self.moods = moods
        }
    }

    static let listed = 25
    static let listedTracks = 60
    static let wishes = 40
    /// Enough to count the artists of a mood; 526 tracks for two moods took 1.8 s on a home server.
    static let moodSample = 600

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
            tool("music_of_the_day", "Lists albums, playlists and tracks the person has listened to lately and plays often.", [:]),
            tool("find_tracks", "Checks tracks you have in mind against the person's library, all at once, and returns an ID for each one found.", [
                "tracks": ["type": "array", "items": [
                    "type": "object",
                    "properties": ["artist": ["type": "string"], "title": ["type": "string"]],
                    "required": ["artist", "title"],
                    "additionalProperties": false
                ], "description": "Up to 40 tracks by artist and title."]
            ]),
            tool("library_overview", "Lists the genres and moods the person's music carries, as names for tracks_by_mood.", [:]),
            tool("artists_by_mood", "Lists the artists in the library with tracks carrying any of the given moods, most such tracks first, optionally within one genre.", [
                "moods": ["type": "array", "items": ["type": "string"], "description": "Mood names from library_overview."],
                "genre": ["type": "string", "description": "A genre name from library_overview, or empty for any."]
            ]),
            tool("tracks_by_mood", "Lists tracks carrying any of the given moods, shuffled, optionally within one genre.", [
                "moods": ["type": "array", "items": ["type": "string"], "description": "Mood names from library_overview."],
                "genre": ["type": "string", "description": "A genre name from library_overview, or empty for any."]
            ]),
            tool("similar_tracks", "Lists tracks that sound like the given track, nearest first, for smooth transitions.", [
                "id": ["type": "string", "description": "ID of a track."]
            ]),
            tool("sonic_journey", "Lists tracks that move step by step in sound from one track to another, both included, across genres: a smooth way to change genre or mood.", [
                "from_id": ["type": "string", "description": "ID of the track to start from."],
                "to_id": ["type": "string", "description": "ID of the track to arrive at."]
            ]),
            tool("list_tracks", "Lists the tracks of an album, a playlist or an artist by its ID, to pick single tracks from.", [
                "id": ["type": "string", "description": "ID of an album, playlist or artist."]
            ]),
            tool("play", "Plays items by the IDs other tools returned, in the order given. An album or playlist ID plays it whole.", [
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
        case "find_tracks":
            guard case .array(let wanted)? = input["tracks"] else { return AssistantToolResult("tracks is missing.", isError: true) }
            let pairs = wanted.prefix(Self.wishes).compactMap { wish -> (String, String)? in
                guard let artist = wish["artist"]?.stringValue, let title = wish["title"]?.stringValue else { return nil }
                return (artist, title)
            }
            let library = library
            let found = await withTaskGroup(of: (Int, MediaItem?).self) { group in
                for (index, pair) in pairs.enumerated() {
                    group.addTask { (index, Self.match(pair.1, in: await library.search("\(pair.0) \(pair.1)", kind: .music))) }
                }
                var found = [MediaItem?](repeating: nil, count: pairs.count)
                for await (index, item) in group { found[index] = item }
                return found
            }
            var lines: [String] = []
            for (pair, item) in zip(pairs, found) {
                let label = "\(pair.0) – \(pair.1): "
                if let item {
                    lines.append(label + Self.line(id: register(item), item: item, state: await library.listeningState(of: item)))
                } else {
                    lines.append(label + "not in the library")
                }
            }
            return AssistantToolResult(lines.joined(separator: "\n"))
        case "library_overview":
            let overview = await library.overview()
            guard !overview.genres.isEmpty || !overview.moods.isEmpty else { return AssistantToolResult("This library names no genres or moods.") }
            return AssistantToolResult("Genres: \(overview.genres.joined(separator: ", "))\nMoods: \(overview.moods.joined(separator: ", "))")
        case "artists_by_mood":
            guard case .array(let names)? = input["moods"] else { return AssistantToolResult("moods is missing.", isError: true) }
            let genre = input["genre"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            let counted = Self.artists(of: await library.tracks(moods: names.compactMap(\.stringValue), genre: genre, limit: Self.moodSample))
            guard !counted.isEmpty else { return AssistantToolResult("No tracks with these moods. Use names from library_overview.") }
            let lines = counted.prefix(Self.listedTracks).map { "\(register($0.artist)) · artist · \($0.artist.name) · \($0.tracks) tracks" }
            return AssistantToolResult(lines.joined(separator: "\n"))
        case "tracks_by_mood":
            guard case .array(let names)? = input["moods"] else { return AssistantToolResult("moods is missing.", isError: true) }
            let genre = input["genre"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
            let found = await library.tracks(moods: names.compactMap(\.stringValue), genre: genre, limit: 50)
            return await listing(found, empty: "No tracks with these moods. Use names from library_overview.", limit: Self.listedTracks)
        case "similar_tracks":
            guard let id = input["id"]?.stringValue, let item = items[id] else {
                return AssistantToolResult("Unknown ID. Use an ID a tool returned.", isError: true)
            }
            return await listing(library.similar(to: item), empty: "Nothing sounds like \(item.name).")
        case "sonic_journey":
            guard let from = input["from_id"]?.stringValue.flatMap({ items[$0] }), let to = input["to_id"]?.stringValue.flatMap({ items[$0] }) else {
                return AssistantToolResult("Unknown ID. Use IDs of tracks a tool returned.", isError: true)
            }
            return await listing(library.journey(from: from, to: to), empty: "No way in sound from \(from.name) to \(to.name).", limit: Self.listedTracks)
        case "list_tracks":
            guard let id = input["id"]?.stringValue, let item = items[id] else {
                return AssistantToolResult("Unknown ID. Use an ID a tool returned.", isError: true)
            }
            return await listing(library.tracks(of: item), empty: "No tracks in \(item.name).", limit: Self.listedTracks)
        case "play":
            guard case .array(let wanted)? = input["ids"] else { return AssistantToolResult("ids is missing.", isError: true) }
            let names = wanted.compactMap(\.stringValue)
            let unknown = names.filter { items[$0] == nil }
            guard unknown.isEmpty else { return AssistantToolResult("Unknown IDs: \(unknown.joined(separator: ", ")). Use IDs a tool returned.", isError: true) }
            let mode = input["mode"]?.stringValue.flatMap(Mode.init(rawValue:)) ?? .now
            let started = await library.play(Self.spread(names.compactMap { items[$0] }), mode: mode)
            return started > 0 ? AssistantToolResult("Started \(started) items.") : AssistantToolResult("Nothing could be played.", isError: true)
        default:
            return AssistantToolResult("No tool called \(name).", isError: true)
        }
    }

    private func listing(_ found: [MediaItem], empty: String, limit: Int = LibraryTools.listed) async -> AssistantToolResult {
        guard !found.isEmpty else { return AssistantToolResult(empty) }
        var lines: [String] = []
        for item in found.prefix(limit) {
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

    /// The artists of the tracks with how many distinct tracks each, most first, then by name.
    static func artists(of tracks: [MediaItem]) -> [(artist: MediaItem, tracks: Int)] {
        var seen = Set<String>()
        var counts: [String: (artist: MediaItem, tracks: Int)] = [:]
        for track in tracks where seen.insert(track.uri).inserted {
            guard let reference = track.artists.first, let uri = reference.uri else { continue }
            let artist = counts[uri]?.artist ?? MediaItem(itemId: reference.itemId, provider: reference.provider, name: reference.name, uri: uri, mediaType: .artist)
            counts[uri] = (artist, (counts[uri]?.tracks ?? 0) + 1)
        }
        return counts.values.sorted { $0.tracks != $1.tracks ? $0.tracks > $1.tracks : $0.artist.name < $1.artist.name }
    }

    /// A row of tracks reordered so no artist plays twice in a row where another can go between; anything but tracks stays as given.
    static func spread(_ row: [MediaItem]) -> [MediaItem] {
        guard row.allSatisfy({ $0.mediaType == .track }) else { return row }
        var rest = row
        var result: [MediaItem] = []
        while !rest.isEmpty {
            let previous = result.last?.artists.first?.name
            let index = rest.firstIndex { $0.artists.first?.name != previous } ?? 0
            result.append(rest.remove(at: index))
        }
        return result
    }

    /// A track whose title holds the wanted one, else the first track found.
    static func match(_ title: String, in found: [MediaItem]) -> MediaItem? {
        let tracks = found.filter { $0.mediaType == .track }
        let wanted = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return tracks.first { $0.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(wanted) } ?? tracks.first
    }

    static func line(id: String, item: MediaItem, state: ListeningState) -> String {
        var parts = [id, item.mediaType.rawValue, item.name]
        if !item.subtitle.isEmpty { parts.append(item.subtitle) }
        if item.mediaType == .track, let album = item.album?.name, !album.isEmpty { parts.append(album) }
        if !item.details.genres.isEmpty { parts.append(item.details.genres.prefix(2).joined(separator: "/")) }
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
