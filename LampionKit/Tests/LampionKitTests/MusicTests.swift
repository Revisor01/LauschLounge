import Foundation
import Testing
@testable import LampionKit

@Suite("Musikquellen")
struct MusicSourceTests {
    private func artists() throws -> [MediaItem] {
        try JSONDecoder().decode([LossyItem].self, from: fixture("music_artists_mixed")).compactMap(\.item)
    }

    @Test func providersListKeepsOnlyMusicSources() throws {
        let all = try JSONDecoder().decode([ProviderInstance].self, from: fixture("music_providers"))
        #expect(all.count == 10)
        #expect(all.musicSources.map(\.instanceId) == ["builtin", "plex--example", "spotify--example"])
        #expect(all.musicSources.map(\.name) == ["Music Assistant", "Plex Media Server Library", "Spotify"])
    }

    @Test func audiobookshelfOnlyAuthorIsFilteredOut() throws {
        let author = try #require(try artists().first { $0.itemId == "444" })
        #expect(author.sources.map(\.domain) == ["audiobookshelf"])
        #expect(author.isMusicSource == false)
    }

    @Test func artistWithAudiobookshelfAndSpotifyStays() throws {
        let both = try #require(try artists().first { $0.itemId == "9001" })
        #expect(both.sources.map(\.domain) == ["audiobookshelf", "spotify"])
        #expect(both.isMusicSource == true)
    }

    @Test func spotifyOnlyArtistStays() throws {
        let artist = try #require(try artists().first { $0.itemId == "135" })
        #expect(artist.sources.map(\.domain) == ["spotify"])
        #expect(artist.isMusicSource == true)
    }

    @Test func musicOnlyDropsExactlyTheSpokenWordItems() throws {
        #expect(try artists().musicOnly.map(\.name) == ["Eule", "AC/DC", "3Berlin", "Both Worlds"])
    }

    @Test func sourcesListEachDomainOnceInServerOrder() throws {
        let eule = try #require(try artists().first)
        #expect(eule.sources.map(\.domain) == ["spotify", "plex"])
        #expect(eule.isAvailable(on: "plex--example") == true)
        #expect(eule.isAvailable(on: "spotify") == true)
        #expect(eule.isAvailable(on: "tidal") == false)
        #expect(eule.libraryItemId == "6")
    }

    @Test func itemWithoutMappingsUsesItsProvider() {
        let streamed = MediaItem(itemId: "x", provider: "spotify--example", name: "Queen", uri: "spotify--example://artist/x", mediaType: .artist)
        #expect(streamed.sources.map(\.domain) == ["spotify"])
        #expect(streamed.isMusicSource == true)
        #expect(streamed.libraryItemId == nil)
        let book = MediaItem(itemId: "y", provider: "audiobookshelf--example", name: "Author", uri: "audiobookshelf--example://artist/y", mediaType: .artist)
        #expect(book.isMusicSource == false)
        let plain = MediaItem(itemId: "z", provider: "library", name: "Recent", uri: "library://album/z", mediaType: .album)
        #expect(plain.sources.isEmpty)
        #expect(plain.isMusicSource == true)
    }

    @Test func badgeNamesAndMonograms() {
        #expect(MediaSource(domain: "plex").name == "Plex")
        #expect(MediaSource(domain: "plex").monogram == "P")
        #expect(MediaSource(domain: "plex").kind == .plex)
        #expect(MediaSource(domain: "spotify").monogram == "S")
        #expect(MediaSource(domain: "spotify").kind == .spotify)
        #expect(MediaSource(domain: "builtin").name == "Music Assistant")
        #expect(MediaSource(domain: "builtin").monogram == "MA")
        #expect(MediaSource(domain: "filesystem_local").symbolName == "internaldrive")
        #expect(MediaSource(domain: "filesystem_local").kind == .local)
        #expect(MediaSource(domain: "apple_music").monogram == "AM")
        #expect(MediaSource(domain: "some_new_service").name == "Some New Service")
        #expect(MediaSource(domain: "some_new_service").monogram == "SN")
        #expect(MediaSource(domain: "some_new_service").kind == .other)
        #expect(MediaSource(domain: "audiobookshelf").isSpokenWordOnly == true)
        #expect(MediaSource(provider: "library") == nil)
        #expect(MediaSource(provider: "spotify--example")?.domain == "spotify")
    }

    @Test func referenceBecomesOpenableItem() {
        let artist = MediaItem(reference: ItemReference(itemId: "135", provider: "library", name: "AC/DC"), as: .artist)
        #expect(artist.uri == "library://artist/135")
        #expect(artist.mediaType == .artist)
        #expect(artist.name == "AC/DC")
    }
}

@Suite("Musikbefehle")
struct MusicCommandTests {
    @Test func libraryWithSeveralProvidersSendsList() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).library(.artists, providers: ["plex--example", "spotify--example"], limit: 100, offset: 200)
        #expect(sender.last?.command == "music/artists/library_items")
        #expect(sender.last?.args == ["limit": 100, "offset": 200, "order_by": "sort_name", "provider": ["plex--example", "spotify--example"]])
    }

    @Test func libraryWithOneProviderSendsString() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).library(.tracks, search: "queen", favoritesOnly: true, providers: ["spotify--example"], order: .recentlyAdded, limit: 20)
        #expect(sender.last?.command == "music/tracks/library_items")
        #expect(sender.last?.args == ["limit": 20, "offset": 0, "order_by": "timestamp_added_desc", "provider": "spotify--example", "search": "queen", "favorite": true])
    }

    @Test func libraryWithoutProvidersSendsNoProvider() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).library(.albums, providers: [], order: .random, limit: 12)
        #expect(sender.last?.args == ["limit": 12, "offset": 0, "order_by": "random"])
    }

    @Test func libraryDecodesItemsWithSources() async throws {
        let answer = try JSONDecoder().decode(JSONValue.self, from: fixture("music_artists_mixed"))
        let items = try await MAClient(sender: RecordingSender(answer: answer)).library(.artists, providers: [])
        #expect(items.count == 6)
        #expect(items[3].name == "AC/DC")
        #expect(items[3].providerMappings == [ProviderMapping(itemId: "711MCceyCBcFnzjGY4Q7Un", providerDomain: "spotify", providerInstance: "spotify--example")])
    }

    @Test func providersCommand() async throws {
        let answer = try JSONDecoder().decode(JSONValue.self, from: fixture("music_providers"))
        let sender = RecordingSender(answer: answer)
        let providers = try await MAClient(sender: sender).providers()
        #expect(sender.last?.command == "providers")
        #expect(providers.count == 10)
        #expect(providers[5].instanceId == "plex--example")
    }

    @Test func radioModeIsSet() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).playRadio(uris: ["library://track/1507"], queueId: "q1")
        #expect(sender.last?.command == "player_queues/play_media")
        #expect(sender.last?.args == ["queue_id": "q1", "media": "library://track/1507", "option": "replace", "radio_mode": true])
    }

    @Test func artistAlbumsOfAProvider() async throws {
        let sender = RecordingSender(answer: [])
        _ = try await MAClient(sender: sender).artistAlbums(itemId: "711MCceyCBcFnzjGY4Q7Un", provider: "spotify--example")
        #expect(sender.last?.command == "music/artists/artist_albums")
        #expect(sender.last?.args == ["item_id": "711MCceyCBcFnzjGY4Q7Un", "provider_instance_id_or_domain": "spotify--example"])
    }

    @Test func topTracksOfAnArtist() async throws {
        let sender = RecordingSender(answer: [])
        let artist = MediaItem(itemId: "135", provider: "library", name: "AC/DC", uri: "library://artist/135", mediaType: .artist)
        _ = try await MAClient(sender: sender).artistTopTracks(artist)
        #expect(sender.last?.command == "music/artists/top_tracks")
        #expect(sender.last?.args == ["item_id": "135", "provider_instance_id_or_domain": "library"])
    }

    @Test func favoriteAddUsesUri() async throws {
        let sender = RecordingSender()
        let track = MediaItem(itemId: "1507", provider: "library", name: "Stiff Upper Lip", uri: "library://track/1507", mediaType: .track)
        try await MAClient(sender: sender).setFavorite(track, true)
        #expect(sender.last?.command == "music/favorites/add_item")
        #expect(sender.last?.args == ["item": "library://track/1507"])
    }

    @Test func favoriteRemoveUsesLibraryId() async throws {
        let sender = RecordingSender()
        let track = MediaItem(itemId: "1507", provider: "library", name: "Stiff Upper Lip", uri: "library://track/1507", mediaType: .track)
        try await MAClient(sender: sender).setFavorite(track, false)
        #expect(sender.last?.command == "music/favorites/remove_item")
        #expect(sender.last?.args == ["media_type": "track", "library_item_id": "1507"])
    }

    @Test func favoriteRemoveOfStreamingItemFails() async {
        let sender = RecordingSender()
        let track = MediaItem(itemId: "abc", provider: "spotify--example", name: "T", uri: "spotify--example://track/abc", mediaType: .track)
        await #expect(throws: MAError.self) { try await MAClient(sender: sender).setFavorite(track, false) }
        #expect(sender.last == nil)
    }

    @Test func addToLibraryUsesUri() async throws {
        let sender = RecordingSender()
        let album = MediaItem(itemId: "abc", provider: "spotify--example", name: "A", uri: "spotify--example://album/abc", mediaType: .album)
        let added = try await MAClient(sender: sender).addToLibrary(album)
        #expect(sender.last?.command == "music/library/add_item")
        #expect(sender.last?.args == ["item": "spotify--example://album/abc"])
        #expect(added == nil)
    }

    @Test func queueEditing() async throws {
        let sender = RecordingSender()
        let client = MAClient(sender: sender)
        try await client.moveQueueItem(queueId: "q1", queueItemId: "i7", shift: -2)
        #expect(sender.last?.command == "player_queues/move_item")
        #expect(sender.last?.args == ["queue_id": "q1", "queue_item_id": "i7", "pos_shift": -2])
        try await client.deleteQueueItem(queueId: "q1", queueItemId: "i7")
        #expect(sender.last?.command == "player_queues/delete_item")
        #expect(sender.last?.args == ["queue_id": "q1", "item_id_or_index": "i7"])
        try await client.clearQueue(queueId: "q1")
        #expect(sender.last?.command == "player_queues/clear")
        #expect(sender.last?.args == ["queue_id": "q1"])
    }
}

@Suite("Wellenform und Alben")
struct MusicShapeTests {
    private func track(_ id: String, disc: Int?, number: Int?) throws -> MediaItem {
        var json = "{\"item_id\":\"\(id)\",\"provider\":\"library\",\"name\":\"T\(id)\",\"media_type\":\"track\""
        if let disc { json += ",\"disc_number\":\(disc)" }
        if let number { json += ",\"track_number\":\(number)" }
        return try JSONDecoder().decode(MediaItem.self, from: Data((json + "}").utf8))
    }

    @Test func tracksGroupByDiscInOrder() throws {
        let tracks = [
            try track("a", disc: 2, number: 1), try track("b", disc: 1, number: 2),
            try track("c", disc: 1, number: 1), try track("d", disc: nil, number: 3), try track("e", disc: 0, number: nil)
        ]
        let groups = DiscGroup.group(tracks)
        #expect(groups.map(\.disc) == [1, 2])
        #expect(groups[0].tracks.map(\.itemId) == ["c", "b", "d", "e"])
        #expect(groups[1].tracks.map(\.itemId) == ["a"])
    }

    @Test func measuredWaveformIsResampledAndScaled() {
        #expect(WaveformSamples.resampled([0.1, 0.1, 0.4, 0.4, 0.2, 0.2], count: 3) == [0.25, 1, 0.5])
        #expect(WaveformSamples.resampled([0.5, 1], count: 4) == [0.5, 0.5, 1, 1])
        #expect(WaveformSamples.resampled([0, 0], count: 2) == [0, 0])
        #expect(WaveformSamples.resampled([], count: 4) == [])
    }

    @Test func decorativeWaveformIsStablePerSeed() {
        let first = WaveformSamples.decorative(seed: "library://track/1507", count: 60)
        #expect(first.count == 60)
        #expect(first == WaveformSamples.decorative(seed: "library://track/1507", count: 60))
        #expect(first != WaveformSamples.decorative(seed: "library://track/1508", count: 60))
        #expect(first.allSatisfy { $0 >= 0.08 && $0 <= 1 })
    }

    @Test func serverWaveformIsUsedWhenPresent() async throws {
        let item = MediaItem(itemId: "1507", provider: "library", name: "T", uri: "library://track/1507", mediaType: .track)
        let sender = RecordingSender(answer: [0.2, 0.2, 0.8, 0.8])
        let samples = await MAClient(sender: sender).waveformSamples(for: item, count: 2)
        #expect(sender.last?.command == "audio_analysis/wave_form")
        #expect(sender.last?.args == ["item_id": "1507", "provider_instance_id_or_domain": "library"])
        #expect(samples == WaveformSamples(values: [0.25, 1], isMeasured: true))
    }

    @Test func missingAnalysisFallsBackToPattern() async {
        let item = MediaItem(itemId: "1507", provider: "library", name: "T", uri: "library://track/1507", mediaType: .track)
        let samples = await MAClient(sender: RecordingSender(answer: .null)).waveformSamples(for: item, count: 40)
        #expect(samples.isMeasured == false)
        #expect(samples.values == WaveformSamples.decorative(seed: "library://track/1507", count: 40))
    }
}
