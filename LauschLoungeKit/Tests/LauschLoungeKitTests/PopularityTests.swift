import Foundation
import Testing
@testable import LauschLoungeKit

struct PopularityTests {
    private func track(_ id: String, _ count: Int?) -> MediaItem {
        MediaItem(itemId: id, provider: "plex", name: id, uri: "plex://track/\(id)", mediaType: .track, details: ItemDetails(popularity: count))
    }

    @Test func topThreeOfAnAlbumAreMarked() {
        let tracks = [track("a", 2317), track("b", 1988), track("c", 1500), track("d", 1400), track("e", 100)]
        #expect(Popularity.popular(tracks) == ["plex://track/a", "plex://track/b", "plex://track/c"])
    }

    // Weit unter dem Spitzenreiter zählt ein Titel nicht als beliebt, auch wenn er auf Platz zwei steht.
    @Test func farBehindTheLeaderIsNotPopular() {
        let tracks = [track("a", 1000), track("b", 299), track("c", 250)]
        #expect(Popularity.popular(tracks) == ["plex://track/a"])
    }

    // Gemessen am Album „Vom Himmel hoch“: 1988, 769 und 705 bekommen die Flamme, 610 nicht.
    @Test func measuredAlbumMarksThree() {
        let tracks = [track("a", 218), track("b", 769), track("c", 1988), track("d", 705), track("e", 610), track("f", nil)]
        #expect(Popularity.popular(tracks) == ["plex://track/b", "plex://track/c", "plex://track/d"])
    }

    @Test func withoutCountsNothingIsMarked() {
        #expect(Popularity.popular([track("a", nil), track("b", 0)]).isEmpty)
        #expect(Popularity.popular([]).isEmpty)
    }

    // Ein einzelner Titel mit Zählung ist kein Hinweis auf Beliebtheit im Album.
    @Test func aSingleCountedTrackIsNotMarked() {
        #expect(Popularity.popular([track("a", 50), track("b", nil), track("c", nil)]).isEmpty)
    }
}
