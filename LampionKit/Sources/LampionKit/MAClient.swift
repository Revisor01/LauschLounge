import Foundation

/// Library sections the app lists.
public enum LibrarySection: String, CaseIterable, Sendable, Identifiable {
    case artists, albums, tracks, playlists, radios, audiobooks, podcasts

    public var id: String { rawValue }

    var command: String { "music/\(rawValue)/library_items" }
}

/// Typed Music Assistant commands on top of any command sender.
public struct MAClient: Sendable {
    public let sender: any CommandSending

    public init(sender: any CommandSending) {
        self.sender = sender
    }

    // MARK: State

    /// All players the server knows.
    public func players() async throws -> [Player] {
        try await list("players/all", [:], as: Player.self)
    }

    /// All play queues.
    public func queues() async throws -> [PlayerQueue] {
        try await list("player_queues/all", [:], as: PlayerQueue.self)
    }

    /// The queue currently driving a player.
    public func activeQueue(playerId: String) async throws -> PlayerQueue? {
        let value = try await sender.send("player_queues/get_active_queue", ["player_id": .string(playerId)])
        if value == .null { return nil }
        return try? value.decode(PlayerQueue.self)
    }

    /// Items of a queue; the server advises at most 500 per call.
    public func queueItems(queueId: String, limit: Int = 200, offset: Int = 0) async throws -> [QueueItem] {
        try await list("player_queues/items", ["queue_id": .string(queueId), "limit": .number(Double(min(limit, 500))), "offset": .number(Double(offset))], as: QueueItem.self)
    }

    // MARK: Playback

    /// Transport commands on a queue.
    public enum QueueCommand: String, Sendable {
        case play, pause
        case playPause = "play_pause"
        case stop, next, previous
    }

    /// Sends a transport command to a queue.
    public func queue(_ command: QueueCommand, queueId: String) async throws {
        _ = try await sender.send("player_queues/\(command.rawValue)", ["queue_id": .string(queueId)])
    }

    /// Seeks within the current item.
    public func seek(queueId: String, to seconds: Double) async throws {
        _ = try await sender.send("player_queues/seek", ["queue_id": .string(queueId), "position": .number(seconds.rounded())])
    }

    /// Skips forward or back by seconds, for audiobooks and podcasts.
    public func skip(queueId: String, seconds: Int) async throws {
        _ = try await sender.send("player_queues/skip", ["queue_id": .string(queueId), "seconds": .number(Double(seconds))])
    }

    /// Turns shuffle on or off.
    public func setShuffle(queueId: String, enabled: Bool) async throws {
        _ = try await sender.send("player_queues/shuffle", ["queue_id": .string(queueId), "shuffle_enabled": .bool(enabled)])
    }

    /// Sets the repeat mode.
    public func setRepeat(queueId: String, mode: RepeatMode) async throws {
        _ = try await sender.send("player_queues/repeat", ["queue_id": .string(queueId), "repeat_mode": .string(mode.rawValue)])
    }

    /// Jumps to an item in the queue.
    public func playIndex(queueId: String, queueItemId: String) async throws {
        _ = try await sender.send("player_queues/play_index", ["queue_id": .string(queueId), "index": .string(queueItemId)])
    }

    /// Moves the queue to another player.
    public func transfer(from source: String, to target: String) async throws {
        _ = try await sender.send("player_queues/transfer", [
            "source_queue_id": .string(source), "target_queue_id": .string(target), "auto_play": .bool(true)
        ])
    }

    /// Plays one or more URIs on a queue.
    public func play(uris: [String], queueId: String, option: QueueOption = .play, startItem: String? = nil) async throws {
        var args: [String: JSONValue] = [
            "queue_id": .string(queueId),
            "media": uris.count == 1 ? .string(uris[0]) : .array(uris.map { .string($0) }),
            "option": .string(option.rawValue)
        ]
        if let startItem { args["start_item"] = .string(startItem) }
        _ = try await sender.send("player_queues/play_media", args)
    }

    /// Plays a media item on a queue.
    public func play(_ item: MediaItem, queueId: String, option: QueueOption = .play) async throws {
        try await play(uris: [item.uri], queueId: queueId, option: option)
    }

    /// Sets a player's volume, 0 to 100.
    public func setVolume(playerId: String, level: Int) async throws {
        _ = try await sender.send("players/cmd/volume_set", ["player_id": .string(playerId), "volume_level": .number(Double(max(0, min(100, level))))])
    }

    /// Lets players join or leave the group the target leads; they then play what the target plays, in sync.
    public func setGroupMembers(of target: String, adding: [String] = [], removing: [String] = []) async throws {
        _ = try await sender.send("players/cmd/set_members", [
            "target_player": .string(target),
            "player_ids_to_add": .array(adding.map { .string($0) }),
            "player_ids_to_remove": .array(removing.map { .string($0) })
        ])
    }

    /// Sets the volume of a whole group; the server keeps the members' levels relative to each other.
    public func setGroupVolume(playerId: String, level: Int) async throws {
        _ = try await sender.send("players/cmd/group_volume", ["player_id": .string(playerId), "volume_level": .number(Double(max(0, min(100, level))))])
    }

    /// Mutes or unmutes a player.
    public func setMuted(playerId: String, muted: Bool) async throws {
        _ = try await sender.send("players/cmd/volume_mute", ["player_id": .string(playerId), "muted": .bool(muted)])
    }

    // MARK: Library

    /// A page of one library section, sorted by name.
    public func library(_ section: LibrarySection, search: String? = nil, favoritesOnly: Bool = false, limit: Int = 100, offset: Int = 0) async throws -> [MediaItem] {
        var args: [String: JSONValue] = [
            "limit": .number(Double(limit)), "offset": .number(Double(offset)), "order_by": "sort_name"
        ]
        if let search, !search.isEmpty { args["search"] = .string(search) }
        if favoritesOnly { args["favorite"] = true }
        return try await mediaList(section.command, args)
    }

    /// Tracks of an album.
    public func albumTracks(_ album: MediaItem) async throws -> [MediaItem] {
        try await mediaList("music/albums/album_tracks", itemArgs(album))
    }

    /// Albums of an artist.
    public func artistAlbums(_ artist: MediaItem) async throws -> [MediaItem] {
        try await mediaList("music/artists/artist_albums", itemArgs(artist))
    }

    /// Tracks of a playlist.
    public func playlistTracks(_ playlist: MediaItem) async throws -> [MediaItem] {
        try await mediaList("music/playlists/playlist_tracks", itemArgs(playlist))
    }

    /// Episodes of a podcast.
    public func podcastEpisodes(_ podcast: MediaItem) async throws -> [MediaItem] {
        try await mediaList("music/podcasts/podcast_episodes", itemArgs(podcast))
    }

    /// Recently played items, newest first.
    public func recentlyPlayed(limit: Int = 20, types: [MediaType] = []) async throws -> [MediaItem] {
        var args: [String: JSONValue] = ["limit": .number(Double(limit))]
        if !types.isEmpty { args["media_types"] = .array(types.map { .string($0.rawValue) }) }
        return try await mediaList("music/recently_played_items", args)
    }

    /// Audiobooks and episodes started but not finished.
    public func inProgress(limit: Int = 20) async throws -> [MediaItem] {
        try await mediaList("music/in_progress_items", ["limit": .number(Double(limit))])
    }

    /// Searches all providers, library first in the server's own order.
    public func search(_ query: String, limit: Int = 20) async throws -> SearchResults {
        let value = try await sender.send("music/search", ["search_query": .string(query), "limit": .number(Double(limit))])
        return try value.decode(SearchResults.self)
    }

    /// Adds an item to the favorites.
    public func addFavorite(_ item: MediaItem) async throws {
        _ = try await sender.send("music/favorites/add_item", ["item": .string(item.uri)])
    }

    // MARK: Helpers

    private func itemArgs(_ item: MediaItem) -> [String: JSONValue] {
        ["item_id": .string(item.itemId), "provider_instance_id_or_domain": .string(item.provider)]
    }

    private func mediaList(_ command: String, _ args: [String: JSONValue]) async throws -> [MediaItem] {
        let value = try await sender.send(command, args)
        let items: JSONValue = if case .object = value, let inner = value["items"] { inner } else { value }
        return try items.decode([LossyItem].self).compactMap(\.item)
    }

    private func list<T: Decodable>(_ command: String, _ args: [String: JSONValue], as type: T.Type) async throws -> [T] {
        let value = try await sender.send(command, args)
        guard case .array(let elements) = value else { throw MAError.unexpectedResponse }
        return elements.compactMap { try? $0.decode(T.self) }
    }
}
