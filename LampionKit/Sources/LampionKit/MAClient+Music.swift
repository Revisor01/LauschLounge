import Foundation

/// How a library page is sorted.
public enum LibraryOrder: String, Sendable {
    case name = "sort_name"
    case recentlyAdded = "timestamp_added_desc"
    case random
}

public extension MAClient {
    // MARK: Sources

    /// Every provider instance of the server; the music sources are a subset.
    func providers() async throws -> [ProviderInstance] {
        let value = try await sender.send("providers", [:])
        guard case .array(let elements) = value else { throw MAError.unexpectedResponse }
        return elements.compactMap { try? $0.decode(ProviderInstance.self) }
    }

    // MARK: Library

    /// A library page limited to provider instances; an empty list means all of them.
    func library(
        _ section: LibrarySection, search: String? = nil, favoritesOnly: Bool = false, providers: [String],
        order: LibraryOrder = .name, limit: Int = 100, offset: Int = 0
    ) async throws -> [MediaItem] {
        var args: [String: JSONValue] = [
            "limit": .number(Double(limit)), "offset": .number(Double(offset)), "order_by": .string(order.rawValue)
        ]
        if let search, !search.isEmpty { args["search"] = .string(search) }
        if favoritesOnly { args["favorite"] = true }
        if providers.count == 1 {
            args["provider"] = .string(providers[0])
        } else if !providers.isEmpty {
            args["provider"] = .array(providers.map { .string($0) })
        }
        return try await musicList("music/\(section.rawValue)/library_items", args)
    }

    /// The newest additions of each source, taken in turns; one source's large import would otherwise fill the shelf.
    func recentlyAddedMixed(_ section: LibrarySection, providers: [String], limit: Int = 20) async throws -> [MediaItem] {
        guard providers.count > 1 else { return try await library(section, providers: providers, order: .recentlyAdded, limit: limit) }
        let lists = try await withThrowingTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask {
                    let items = (try? await library(section, providers: [provider], order: .recentlyAdded, limit: limit)) ?? []
                    return (index, items)
                }
            }
            var all: [(Int, [MediaItem])] = []
            for try await entry in group { all.append(entry) }
            return all.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return ShelfMix.alternating(lists, limit: limit)
    }

    /// Tracks added to the library last.
    func recentlyAddedTracks(limit: Int = 20) async throws -> [MediaItem] {
        try await musicList("music/recently_added_tracks", ["limit": .number(Double(limit))])
    }

    /// Albums of an artist as one provider knows them; "library" lists only what the library holds.
    func artistAlbums(itemId: String, provider: String) async throws -> [MediaItem] {
        try await musicList("music/artists/artist_albums", ["item_id": .string(itemId), "provider_instance_id_or_domain": .string(provider)])
    }

    /// The artist's most played tracks, from the streaming source when there is one.
    func artistTopTracks(_ artist: MediaItem) async throws -> [MediaItem] {
        try await musicList("music/artists/top_tracks", ["item_id": .string(artist.itemId), "provider_instance_id_or_domain": .string(artist.provider)])
    }

    /// The artist's tracks; for a library artist those in the library.
    func artistTracks(_ artist: MediaItem) async throws -> [MediaItem] {
        try await musicList("music/artists/artist_tracks", ["item_id": .string(artist.itemId), "provider_instance_id_or_domain": .string(artist.provider)])
    }

    /// Adds a streaming item to the library and returns the library item.
    @discardableResult
    func addToLibrary(_ item: MediaItem) async throws -> MediaItem? {
        try? await sender.send("music/library/add_item", ["item": .string(item.uri)]).decode(MediaItem.self)
    }

    /// Sets or clears the favorite mark; clearing needs the library item.
    func setFavorite(_ item: MediaItem, _ favorite: Bool) async throws {
        if favorite {
            _ = try await sender.send("music/favorites/add_item", ["item": .string(item.uri)])
        } else {
            guard let id = item.libraryItemId else { throw MAError.unexpectedResponse }
            _ = try await sender.send("music/favorites/remove_item", ["media_type": .string(item.mediaType.rawValue), "library_item_id": .string(id)])
        }
    }

    // MARK: Playback

    /// Starts an endless mix seeded by tracks, albums, artists or playlists.
    func playRadio(uris: [String], queueId: String, option: QueueOption = .replace) async throws {
        _ = try await sender.send("player_queues/play_media", [
            "queue_id": .string(queueId),
            "media": uris.count == 1 ? .string(uris[0]) : .array(uris.map { .string($0) }),
            "option": .string(option.rawValue),
            "radio_mode": true
        ])
    }

    // MARK: Queue

    /// Moves a queue item by a number of places, down when positive; 0 makes it play next.
    func moveQueueItem(queueId: String, queueItemId: String, shift: Int) async throws {
        _ = try await sender.send("player_queues/move_item", [
            "queue_id": .string(queueId), "queue_item_id": .string(queueItemId), "pos_shift": .number(Double(shift))
        ])
    }

    /// Removes one item from a queue.
    func deleteQueueItem(queueId: String, queueItemId: String) async throws {
        _ = try await sender.send("player_queues/delete_item", ["queue_id": .string(queueId), "item_id_or_index": .string(queueItemId)])
    }

    /// Empties a queue.
    func clearQueue(queueId: String) async throws {
        _ = try await sender.send("player_queues/clear", ["queue_id": .string(queueId)])
    }

    // MARK: Waveform

    /// Measured energy of a track, if the server analysed it.
    func measuredWaveform(for item: MediaItem) async throws -> [Double]? {
        let value = try await sender.send("audio_analysis/wave_form", ["item_id": .string(item.itemId), "provider_instance_id_or_domain": .string(item.provider)])
        guard case .array(let elements) = value else { return nil }
        let numbers = elements.compactMap { element -> Double? in
            if case .number(let number) = element { return number }
            return nil
        }
        return numbers.isEmpty ? nil : numbers
    }

    /// Bars for the scrubber: measured when the server has an analysis, otherwise a pattern from the URI.
    func waveformSamples(for item: MediaItem, count: Int) async -> WaveformSamples {
        if let energy = try? await measuredWaveform(for: item) {
            let bars = WaveformSamples.resampled(energy, count: count)
            if bars.contains(where: { $0 > 0 }) { return WaveformSamples(values: bars, isMeasured: true) }
        }
        return WaveformSamples(values: WaveformSamples.decorative(seed: item.uri, count: count), isMeasured: false)
    }

    // MARK: Helpers

    private func musicList(_ command: String, _ args: [String: JSONValue]) async throws -> [MediaItem] {
        let value = try await sender.send(command, args)
        let items: JSONValue = if case .object = value, let inner = value["items"] { inner } else { value }
        return try items.decode([LossyItem].self).compactMap(\.item)
    }
}
