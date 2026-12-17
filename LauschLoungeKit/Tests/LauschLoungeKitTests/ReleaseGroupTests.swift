import Foundation
import Testing
@testable import LauschLoungeKit

struct ReleaseGroupTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    func episode(_ id: String, _ date: String?) -> MediaItem {
        MediaItem(itemId: id, provider: "feed", name: id, uri: id, mediaType: .podcastEpisode, details: ItemDetails(releaseDate: date))
    }

    @Test func sortsUnderTheRightHeadingsKeepingOrder() {
        let now = ISO8601DateFormatter().date(from: "2026-12-04T20:00:00Z")!
        let episodes = [
            episode("today", "2026-12-04T06:00:00Z"),
            episode("yesterday", "2026-12-03T10:00:00Z"),
            episode("week", "2026-11-29T10:00:00Z"),
            episode("today2", "2026-12-04T01:00:00Z"),
            episode("month", "2026-11-10T10:00:00Z"),
            episode("old", "2026-09-01T10:00:00Z"),
            episode("none", nil),
        ]
        let groups = ReleaseGroup.split(episodes, now: now, calendar: calendar)
        #expect(groups.map(\.group) == [.today, .yesterday, .thisWeek, .thisMonth, .older, .undated])
        #expect(groups[0].episodes.map(\.uri) == ["today", "today2"])
        #expect(groups.map(\.episodes.count) == [2, 1, 1, 1, 1, 1])
    }

    @Test func dayBoundaryFollowsTheLocalCalendar() {
        // 23:30 UTC on the 3rd is already the 4th in Berlin.
        let now = ISO8601DateFormatter().date(from: "2026-12-04T12:00:00Z")!
        let groups = ReleaseGroup.split([episode("late", "2026-12-03T23:30:00Z")], now: now, calendar: calendar)
        #expect(groups.map(\.group) == [.today])
    }

    @Test func emptyGivesNoHeadings() {
        #expect(ReleaseGroup.split([], calendar: calendar).isEmpty)
    }
}
