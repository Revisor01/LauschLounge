import Foundation

public extension MAClient {
    /// The full item for a URI; list endpoints leave out chapters and the play state of mappings.
    func item(uri: String) async throws -> MediaItem {
        try await sender.send("music/item_by_uri", ["uri": .string(uri)]).decode(MediaItem.self)
    }

    /// A page of the audiobook shelf, newest first.
    func audiobooks(limit: Int = 250, offset: Int = 0) async throws -> [MediaItem] {
        let value = try await sender.send("music/audiobooks/library_items", [
            "limit": .number(Double(limit)), "offset": .number(Double(offset)), "order_by": "timestamp_added_desc"
        ])
        let items: JSONValue = if case .object = value, let inner = value["items"] { inner } else { value }
        return try items.decode([LossyItem].self).compactMap(\.item)
    }

    /// The whole shelf, newest first, fetched as parallel pages; the server answers several at once.
    func allAudiobooks(pageSize: Int = 500, limit: Int = 10_000) async throws -> [MediaItem] {
        let counted = try await sender.send("music/audiobooks/count", [:])
        guard case .number(let total) = counted else { throw MAError.unexpectedResponse }
        let offsets = Array(stride(from: 0, to: min(Int(total), limit), by: pageSize))
        return try await withThrowingTaskGroup(of: (Int, [MediaItem]).self) { group in
            for offset in offsets {
                group.addTask { (offset, try await audiobooks(limit: pageSize, offset: offset)) }
            }
            var pages: [Int: [MediaItem]] = [:]
            for try await (offset, page) in group { pages[offset] = page }
            var seen = Set<String>()
            return offsets.flatMap { pages[$0] ?? [] }.filter { seen.insert($0.uri).inserted }
        }
    }

    /// Started audiobooks and episodes with duration and position; the plain command only returns references.
    func continueListening(limit: Int = 20) async throws -> [MediaItem] {
        let references = try await inProgress(limit: limit)
        return await withTaskGroup(of: (Int, MediaItem?).self) { group in
            for (index, reference) in references.enumerated() {
                group.addTask { (index, try? await item(uri: reference.uri)) }
            }
            var resolved: [(Int, MediaItem)] = []
            for await (index, item) in group {
                if let item { resolved.append((index, item)) }
            }
            return resolved.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Marks an audiobook or episode as finished.
    func markPlayed(_ item: MediaItem) async throws {
        _ = try await sender.send("music/mark_played", ["media_item": item.reference, "fully_played": true])
    }

    /// Stores how far an audiobook or episode was heard, for listening that happened away from the server.
    func reportProgress(_ item: MediaItem, seconds: Int, finished: Bool) async throws {
        _ = try await sender.send("music/mark_played", [
            "media_item": item.reference, "fully_played": .bool(finished), "seconds_played": .number(Double(max(0, seconds)))
        ])
    }

    /// Clears the play state of an audiobook or episode.
    func markUnplayed(_ item: MediaItem) async throws {
        _ = try await sender.send("music/mark_unplayed", ["media_item": item.reference])
    }

    /// Sets how fast the current audiobook or episode of a queue plays.
    func setPlaybackSpeed(queueId: String, speed: Double) async throws {
        _ = try await sender.send("player_queues/set_playback_speed", ["queue_id": .string(queueId), "speed": .number(speed)])
    }

    /// Stops a player after the given seconds; returns the expiry as a Unix time.
    @discardableResult
    func setSleepTimer(playerId: String, seconds: Int) async throws -> Double? {
        let value = try await sender.send("players/sleep_timer/set", ["player_id": .string(playerId), "seconds": .number(Double(seconds))])
        if case .number(let expiry) = value { return expiry }
        return nil
    }

    /// The expiry of a player's sleep timer as a Unix time, or nil without one.
    func sleepTimer(playerId: String) async throws -> Double? {
        let value = try await sender.send("players/sleep_timer/get", ["player_id": .string(playerId)])
        if case .number(let expiry) = value { return expiry }
        return nil
    }

    /// Removes a player's sleep timer.
    func clearSleepTimer(playerId: String) async throws {
        _ = try await sender.send("players/sleep_timer/clear", ["player_id": .string(playerId)])
    }
}

extension MediaItem {
    /// The short reference form the server accepts in place of a full item.
    var reference: JSONValue {
        [
            "item_id": .string(itemId), "provider": .string(provider), "name": .string(name),
            "media_type": .string(mediaType.rawValue), "uri": .string(uri)
        ]
    }
}
