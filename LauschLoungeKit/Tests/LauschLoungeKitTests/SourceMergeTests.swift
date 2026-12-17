import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Gleiche Einträge mehrerer Server")
struct SourceMergeTests {
    private func album(_ id: String, _ provider: String, _ name: String, by artist: String, mapped: Bool = true) -> MediaItem {
        MediaItem(
            itemId: id, provider: provider, name: name, uri: "\(provider)://album/\(id)", mediaType: .album,
            artists: [ItemReference(itemId: "a-\(id)", provider: provider, name: artist, uri: nil, mediaType: .artist)],
            providerMappings: mapped ? [ProviderMapping(itemId: id, providerDomain: provider, providerInstance: provider)] : []
        )
    }

    // Dasselbe Album bei Plex und Navidrome wird ein Eintrag mit beiden Servern; Plex bleibt vorn und spielt.
    @Test func sameAlbumBecomesOne() {
        let merged = SourceMerge.combined([
            album("1", "plex", "Born to Run", by: "Bruce Springsteen"),
            album("2", "plex", "Nebraska", by: "Bruce Springsteen"),
            album("x9", "subsonic", "Born To Run", by: "bruce springsteen"),
        ])
        #expect(merged.map(\.uri) == ["plex://album/1", "plex://album/2"])
        #expect(merged[0].providerMappings.map(\.providerDomain) == ["plex", "subsonic"])
        #expect(merged[0].providerMappings.map(\.itemId) == ["1", "x9"])
        #expect(merged[0].sources.map(\.domain) == ["plex", "subsonic"])
        #expect(merged[1].sources.map(\.domain) == ["plex"])
    }

    // Umlaute und Groß-/Kleinschreibung zählen nicht, andere Künstler schon.
    @Test func spellingFoldsButArtistsDiffer() {
        let merged = SourceMerge.combined([
            album("1", "plex", "Schöne Lieder", by: "Rolf Zuckowski"),
            album("2", "jellyfin", "Schoene Lieder", by: "ROLF ZUCKOWSKI"),
            album("3", "subsonic", "Schöne Lieder", by: "Detlev Jöcker"),
        ])
        #expect(merged.map(\.uri) == ["plex://album/1", "subsonic://album/3"])
        #expect(merged[0].sources.map(\.domain) == ["plex", "jellyfin"])
    }

    // Ein Eintrag ohne eigene Zuordnung bringt seinen Server trotzdem mit.
    @Test func unmappedItemStillNamesItsServer() {
        let merged = SourceMerge.combined([
            album("1", "plex", "Nebraska", by: "Bruce Springsteen", mapped: false),
            album("7", "jellyfin", "Nebraska", by: "Bruce Springsteen", mapped: false),
        ])
        #expect(merged.count == 1)
        #expect(merged[0].providerMappings.map(\.providerDomain) == ["plex", "jellyfin"])
    }

    // Wiederholt sich derselbe Eintrag, kommt sein Server nicht doppelt hinein.
    @Test func repeatsAddNothing() {
        let one = album("1", "plex", "Nebraska", by: "Bruce Springsteen")
        let merged = SourceMerge.combined([one, one])
        #expect(merged == [one])
    }

    // Wiedergabelisten gehören jedem Server selbst und bleiben getrennt.
    @Test func playlistsStaySeparate() {
        let a = MediaItem(itemId: "1", provider: "plex", name: "Auto", uri: "plex://playlist/1", mediaType: .playlist)
        let b = MediaItem(itemId: "2", provider: "subsonic", name: "Auto", uri: "subsonic://playlist/2", mediaType: .playlist)
        #expect(SourceMerge.combined([a, b]).map(\.uri) == ["plex://playlist/1", "subsonic://playlist/2"])
    }

    // Eine große Bibliothek von zwei Servern bleibt beim Nachladen jeder Seite schnell genug.
    @Test func thousandsStayFast() {
        let plex = (0..<4000).map { album("p\($0)", "plex", "Album \($0)", by: "Künstler \($0 % 300)") }
        let subsonic = (0..<4000).map { album("s\($0)", "subsonic", "Album \($0)", by: "Künstler \($0 % 300)") }
        let start = ContinuousClock.now
        let merged = SourceMerge.combined(plex + subsonic)
        let elapsed = ContinuousClock.now - start
        print("MEASURE merge 8000 albums: \(elapsed)")
        #expect(merged.count == 4000)
        #expect(merged.allSatisfy { $0.sources.count == 2 })
        #expect(elapsed < .seconds(1))
    }
}
