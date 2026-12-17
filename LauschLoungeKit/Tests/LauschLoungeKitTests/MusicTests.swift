import Foundation
import Testing
@testable import LauschLoungeKit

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
        #expect(MediaSource(domain: "spotify").kind == .other)
        #expect(MediaSource(domain: "builtin").name == "Music Assistant")
        #expect(MediaSource(domain: "builtin").monogram == "MA")
        #expect(MediaSource(domain: "filesystem_local").symbolName == "internaldrive")
        #expect(MediaSource(domain: "filesystem_local").kind == .local)
        #expect(MediaSource(domain: "apple_music").monogram == "AM")
        #expect(MediaSource(domain: "some_new_service").name == "Some New Service")
        #expect(MediaSource(domain: "some_new_service").monogram == "SN")
        #expect(MediaSource(domain: "some_new_service").kind == .other)
        #expect(MediaSource(domain: "audiobookshelf").isSpokenWordOnly == true)
        #expect(MediaSource(domain: "abs").name == "Audiobookshelf")
        #expect(MediaSource(domain: "abs").isSpokenWordOnly == true)
        #expect(MediaSource(domain: "feed").name == "Podcast")
        #expect(MediaSource(domain: "feed").isSpokenWordOnly == true)
        #expect(MediaSource(domain: "radio").name == "Radio")
        #expect(MediaSource(domain: "radio").isSpokenWordOnly == false)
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


}
