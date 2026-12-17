import Foundation
import Testing
@testable import LauschLoungeKit

struct NewEpisodesTests {
    func episode(_ id: String, _ date: String?) -> MediaItem {
        MediaItem(itemId: id, provider: "feed", name: id, uri: id, mediaType: .podcastEpisode, details: ItemDetails(releaseDate: date))
    }

    let day = { (text: String) in ISO8601DateFormatter().date(from: text + "T00:00:00Z")! }

    @Test func firstLookAnnouncesNothingAndRemembersTheNewest() {
        let episodes = [episode("a", "2026-12-01T00:00:00Z"), episode("b", "2026-12-03T00:00:00Z")]
        let result = NewEpisodes.since(nil, in: episodes)
        #expect(result.fresh.isEmpty)
        #expect(result.mark == day("2026-12-03"))
    }

    @Test func onlyEpisodesAfterTheMarkAreNewestFirst() {
        let episodes = [
            episode("old", "2026-12-01T00:00:00Z"), episode("new", "2026-12-04T00:00:00Z"),
            episode("newer", "2026-12-05T00:00:00Z"), episode("undated", nil),
        ]
        let result = NewEpisodes.since(day("2026-12-03"), in: episodes)
        #expect(result.fresh.map(\.uri) == ["newer", "new"])
        #expect(result.mark == day("2026-12-05"))
    }

    @Test func nothingNewKeepsTheMark() {
        let result = NewEpisodes.since(day("2026-12-03"), in: [episode("a", "2026-12-02T00:00:00Z")])
        #expect(result.fresh.isEmpty)
        #expect(result.mark == day("2026-12-03"))
    }

    @Test func aFeedThatDumpsItsArchiveAnnouncesOnlyAFew() {
        let episodes = (1...20).map { episode("e\($0)", String(format: "2026-12-%02dT00:00:00Z", $0 + 4)) }
        let result = NewEpisodes.since(day("2026-12-01"), in: episodes)
        #expect(result.fresh.count == NewEpisodes.most)
        #expect(result.fresh.first?.uri == "e20")
        #expect(result.mark == day("2026-12-24"))
    }
}
