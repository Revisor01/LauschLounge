import Foundation
import Testing
@testable import LampionKit

@Suite("MusicMatch")
struct MusicMatchTests {
    private func item(_ name: String, _ type: MediaType, id: String = UUID().uuidString) -> MediaItem {
        MediaItem(itemId: id, provider: "spotify", name: name, uri: "spotify:\(type.rawValue):\(id)", mediaType: type, providerMappings: [])
    }

    @Test func keysIgnoreCaseAccentsAndAdditions() {
        #expect(MusicMatch.key("Die Ärzte") == MusicMatch.key("die arzte"))
        #expect(MusicMatch.key("Unrockbar (Deluxe Edition)") == "unrockbar")
        #expect(MusicMatch.key("Live [Remastered]") == "live")
        #expect(MusicMatch.key("AC/DC") == "acdc")
        #expect(MusicMatch.key("Vom Himmel hoch, da komm' ich her") == "vomhimmelhochdakommichher")
    }

    @Test func onlyTheSameArtistMatches() {
        let candidates = [
            item("Michael Raphael", .album, id: "x"),
            item("Michael Raphael & Band", .artist, id: "a"),
            item("michael raphael", .artist, id: "b"),
            item("Michael Raphael", .artist, id: "c")
        ]
        #expect(MusicMatch.artist(named: "Michael Raphael", among: candidates)?.itemId == "b")
        #expect(MusicMatch.artist(named: "Max Raabe", among: candidates) == nil)
        #expect(MusicMatch.artist(named: "  ", among: candidates) == nil)
    }

    // Die Suche nach dem Namen liefert auch Sampler anderer Künstler; nur Alben des Künstlers selbst zählen.
    @Test func searchedAlbumsOnlyByTheArtist() {
        func album(_ name: String, by artist: String) -> MediaItem {
            MediaItem(
                itemId: name, provider: "spotify", name: name, uri: "spotify:album:\(name)", mediaType: .album,
                artists: [ItemReference(itemId: artist, provider: "spotify", name: artist, uri: "spotify:artist:\(artist)", mediaType: .artist)]
            )
        }
        let found = [album("Diamonds", by: "Elton John"), album("Elton John Tribute", by: "Various Artists"), album("Madman", by: "elton john")]
        #expect(MusicMatch.albums(by: "Elton John", among: found).map(\.name) == ["Diamonds", "Madman"])
        #expect(MusicMatch.albums(by: "", among: found).isEmpty)
    }

    @Test func albumsTheLibraryAlreadyHasAreLeftOut() {
        let own = [item("Funk It Up", .album)]
        let others = [
            item("Funk It Up (Remastered)", .album, id: "1"),
            item("Second Album", .album, id: "2"),
            item("Second Album", .album, id: "3"),
            item("Third", .album, id: "4")
        ]
        #expect(MusicMatch.missing(others, from: own).map(\.itemId) == ["2", "4"])
        #expect(MusicMatch.missing(others, from: []).map(\.itemId) == ["1", "2", "4"])
    }
}
