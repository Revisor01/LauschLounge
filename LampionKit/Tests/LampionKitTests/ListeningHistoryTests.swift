import Foundation
import Testing
@testable import LampionKit

struct ListeningHistoryTests {
    private func item(_ uri: String) -> MediaItem { MediaItem(itemId: uri, provider: "abs", name: uri, uri: uri, mediaType: .audiobook) }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aResumeIsNoNewPlay() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.started(item("a"), at: start.addingTimeInterval(10 * 60))
        #expect(history.entry(for: "a")?.plays == 1)
        history.started(item("a"), at: start.addingTimeInterval(3 * 60 * 60))
        #expect(history.entry(for: "a")?.plays == 2)
        #expect(history.entry(for: "a")?.firstPlayed == start)
    }

    @Test func finishesAreCountedOncePerListening() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.finished(item("a"), at: start.addingTimeInterval(60))
        history.finished(item("a"), at: start.addingTimeInterval(61))
        #expect(history.entry(for: "a")?.finishes == 1)
        history.started(item("a"), at: start.addingTimeInterval(120))
        #expect(history.entry(for: "a")?.plays == 2)
        history.finished(item("a"), at: start.addingTimeInterval(180))
        #expect(history.entry(for: "a")?.finishes == 2)
        #expect(history.entry(for: "a")?.lastFinished == start.addingTimeInterval(180))
    }

    @Test func newestFirstAndGroupedByDay() {
        var history = ListeningHistory()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        history.started(item("a"), at: start)
        history.started(item("b"), at: start.addingTimeInterval(60))
        history.started(item("c"), at: start.addingTimeInterval(2 * 86400))
        #expect(history.entries.map(\.item.uri) == ["c", "b", "a"])
        let days = history.byDay(calendar: calendar)
        #expect(days.map { $0.entries.map(\.item.uri) } == [["c"], ["b", "a"]])
        history.remove("b")
        #expect(history.entries.map(\.item.uri) == ["c", "a"])
    }

    @Test func aFinishWithoutStartStillCounts() {
        var history = ListeningHistory()
        history.finished(item("x"), at: start)
        #expect(history.entry(for: "x")?.plays == 1)
        #expect(history.entry(for: "x")?.finishes == 1)
    }

    @Test func downloadsBySort() {
        func record(_ uri: String, _ type: MediaType, _ bytes: Int64) -> DownloadRecord {
            DownloadRecord(item: MediaItem(itemId: uri, provider: "x", name: uri, uri: uri, mediaType: type), podcast: nil, fileName: uri, bytes: bytes, added: start)
        }
        let index = DownloadIndex(records: [record("t", .track, 5), record("e1", .podcastEpisode, 7), record("e2", .podcastEpisode, 3), record("b", .audiobook, 100)])
        #expect(index.bytes(of: .podcastEpisode) == 10)
        #expect(index.records(of: .podcastEpisode).count == 2)
        #expect(index.bytes(of: .track) == 5)
        #expect(index.bytes(of: .audiobook) == 100)
    }
}
