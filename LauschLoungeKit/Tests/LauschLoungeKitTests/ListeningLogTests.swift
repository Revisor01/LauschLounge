import Foundation
import Testing
@testable import LauschLoungeKit

struct ListeningLogTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    func date(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute, second: second))!
    }

    @Test func addsTimeByDayAndKind() {
        var log = ListeningLog()
        log.add(from: date(4, 10), to: date(4, 10, 1), kind: .music, calendar: calendar)
        log.add(from: date(4, 10, 1), to: date(4, 10, 1, 30), kind: .music, calendar: calendar)
        log.add(from: date(4, 11), to: date(4, 11, 0, 45), kind: .audiobook, calendar: calendar)
        #expect(log.seconds(on: date(4, 20), calendar: calendar) == [.music: 90, .audiobook: 45])
        #expect(log.totals == ["2026-12-04": 135])
        #expect(log.byKind == [.music: 90, .audiobook: 45])
    }

    @Test func gapLongerThanAStepCountsOnlyTheStep() {
        var log = ListeningLog()
        log.add(from: date(4, 10), to: date(4, 12), kind: .podcast, calendar: calendar)
        #expect(log.totals == ["2026-12-04": 90])
    }

    @Test func splitsAtMidnight() {
        var log = ListeningLog()
        log.add(from: date(3, 23, 59, 30), to: date(4, 0, 0, 40), kind: .radio, calendar: calendar)
        #expect(log.totals == ["2026-12-03": 30, "2026-12-04": 40])
    }

    @Test func oldLogsAndUnknownKindsStillRead() throws {
        let data = Data(#"{"days":{"2026-12-04":{"music":60,"hoerspiel":30}}}"#.utf8)
        let log = try JSONDecoder().decode(ListeningLog.self, from: data)
        #expect(log.byKind == [.music: 60])
        #expect(log.seconds(on: date(4, 9), calendar: calendar) == [.music: 60])
    }

    @Test func summaryAddsOtherPlayers() {
        let log = ListeningLog(days: [
            "2026-12-04": ["music": 600, "podcast": 300],
            "2026-12-03": ["audiobook": 1200],
            "2026-11-20": ["music": 7200],
        ])
        let summary = ListeningSummary(
            log: log, elsewhereDays: ["2026-12-04": 1161.5, "2026-12-01": 120], elsewhereTotal: 490_777.5,
            now: date(4, 21), calendar: calendar
        )
        #expect(summary.today == 2061.5)
        #expect(summary.week == 2061.5 + 1200 + 120)
        #expect(summary.lastWeek.map(\.seconds) == [0, 0, 0, 120, 0, 1200, 2061.5])
        #expect(summary.lastWeek.first?.day == date(28, 0, month: 11))
        #expect(summary.byKind == [.music: 7800, .podcast: 300, .audiobook: 1200])
        #expect(summary.elsewhere == 490_777.5)
        #expect(summary.total == 9300 + 490_777.5)
        #expect(summary.streak == 2)
        #expect(summary.longestDay == ListeningSummary.Day(day: date(20, 0, month: 11), seconds: 7200))
        // 20.11. und 4.12.2026 sind Freitage, zusammen am meisten.
        #expect(summary.favoriteWeekday == 6)
    }

    @Test func streakStillHoldsBeforeTodaysFirstMinute() {
        let log = ListeningLog(days: ["2026-12-03": ["music": 60], "2026-12-02": ["music": 61], "2026-12-01": ["music": 59]])
        let summary = ListeningSummary(log: log, now: date(4, 8), calendar: calendar)
        #expect(summary.today == 0)
        #expect(summary.streak == 2)
    }

    @Test func emptySummary() {
        let summary = ListeningSummary(log: ListeningLog(), now: date(4, 8), calendar: calendar)
        #expect(summary.total == 0)
        #expect(summary.streak == 0)
        #expect(summary.favoriteWeekday == nil)
        #expect(summary.longestDay == nil)
        #expect(summary.lastWeek.count == 7)
    }

    // Aufbau wie /api/me/listening-stats am 04.12.2026 gegen Audiobookshelf gemessen, gekürzt.
    @Test func readsAudiobookshelfStats() throws {
        let data = Data("""
        {"totalTime":490777.75,"items":{},"days":{"2026-12-03":2645.6,"2026-12-04":1161.7,"2026-12-05":0},
         "dayOfWeek":{"Friday":42247.1},"today":1161.7,"recentSessions":[]}
        """.utf8)
        let stats = try AudiobookshelfClient.listeningStats(from: data)
        #expect(stats.total == 490_777.75)
        #expect(stats.days == ["2026-12-03": 2645.6, "2026-12-04": 1161.7])
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")
        #expect(client.listeningStatsRequest.url?.absoluteString == "https://abs.example/api/me/listening-stats")
    }
}
