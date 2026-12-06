import Foundation
import Testing
@testable import LampionKit

struct FeedbackAsksTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    /// Hört an `days` verschiedenen Tagen und hört `finished` Folgen zu Ende.
    private func used(days: Int, finished: Int) -> FeedbackAsks {
        var asks = FeedbackAsks()
        asks.started(at: start)
        for n in 0..<days { asks.listened(at: day(Double(n)), calendar: calendar) }
        for _ in 0..<finished { asks.finished() }
        return asks
    }

    // Gleich nach dem ersten Start wird nicht gefragt, auch nicht nach viel Hören.
    @Test func notInTheFirstDays() {
        let asks = used(days: 1, finished: 10)
        #expect(asks.due(at: day(2), version: "1.0", child: false) == nil)
    }

    // Ein Tag zählt nur einmal, wie oft auch gehört wird.
    @Test func aDayCountsOnce() {
        var asks = FeedbackAsks()
        asks.started(at: start)
        asks.listened(at: start, calendar: calendar)
        asks.listened(at: start.addingTimeInterval(3_600), calendar: calendar)
        #expect(asks.moments == 1)
    }

    @Test func theReviewComesAfterFiveGoodMoments() {
        #expect(used(days: 2, finished: 2).due(at: day(4), version: "1.0", child: false) == nil)
        #expect(used(days: 2, finished: 3).due(at: day(4), version: "1.0", child: false) == .review)
    }

    // Einmal je Version, und auch bei neuer Version erst nach vier Monaten wieder.
    @Test func theReviewIsAskedOncePerVersionAndRarely() {
        var asks = used(days: 3, finished: 3)
        asks.asked(.review, at: day(4), version: "1.0")
        #expect(asks.due(at: day(5), version: "1.0", child: false) == nil)
        #expect(asks.due(at: day(30), version: "1.1", child: false) == nil)
        #expect(asks.due(at: day(130), version: "1.1", child: false) == .review)
        #expect(asks.due(at: day(130), version: "1.0", child: false) == nil)
    }

    // In Kinderprofilen wird nie gefragt.
    @Test func neverInAChildsProfile() {
        let asks = used(days: 20, finished: 20)
        #expect(asks.due(at: day(30), version: "1.0", child: true) == nil)
    }

    @Test func theSupportRequestComesLaterThanTheReview() {
        var asks = used(days: 10, finished: 5)
        asks.asked(.review, at: day(10), version: "1.0")
        #expect(asks.due(at: day(13), version: "1.0", child: false) == nil)
        #expect(asks.due(at: day(20), version: "1.0", child: false) == .support)
    }

    // Nie in derselben Woche wie die Bewertungsbitte.
    @Test func notInTheWeekOfTheReview() {
        var asks = used(days: 10, finished: 10)
        asks.asked(.review, at: day(20), version: "1.0")
        #expect(asks.due(at: day(24), version: "1.0", child: false) == nil)
        #expect(asks.due(at: day(28), version: "1.0", child: false) == .support)
    }

    @Test func laterAsksAgainAfterSixtyDays() {
        var asks = used(days: 10, finished: 10)
        asks.asked(.review, at: day(1), version: "1.0")
        asks.asked(.support, at: day(20), version: "1.0")
        asks.answered(.later)
        #expect(asks.due(at: day(60), version: "1.0", child: false) == nil)
        #expect(asks.due(at: day(81), version: "1.0", child: false) == .support)
    }

    @Test func noThanksAndATipEndTheRequest() {
        for answer in [FeedbackAsks.Answer.never, .supported] {
            var asks = used(days: 10, finished: 10)
            asks.asked(.review, at: day(1), version: "1.0")
            asks.asked(.support, at: day(20), version: "1.0")
            asks.answered(answer)
            #expect(asks.due(at: day(400), version: "1.0", child: false) == nil)
        }
    }

    // Wer schon aus den Einstellungen etwas gegeben hat, wird nicht gebeten.
    @Test func aTipFromTheSettingsCounts() {
        var asks = used(days: 10, finished: 10)
        asks.asked(.review, at: day(1), version: "1.0")
        asks.answered(.supported)
        #expect(asks.due(at: day(30), version: "1.0", child: false) == nil)
    }

    @Test func survivesBeingStored() throws {
        var asks = used(days: 4, finished: 2)
        asks.asked(.review, at: day(5), version: "1.0")
        let again = try JSONDecoder().decode(FeedbackAsks.self, from: JSONEncoder().encode(asks))
        #expect(again == asks)
    }
}
