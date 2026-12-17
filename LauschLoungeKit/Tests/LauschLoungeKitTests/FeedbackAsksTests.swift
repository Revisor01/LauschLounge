import Foundation
import Testing
@testable import LauschLoungeKit

struct FeedbackAsksTests {
    private func opened(_ times: Int, into asks: inout FeedbackAsks) {
        for _ in 0..<times { asks.opened() }
    }

    @Test func noAskBeforeTheFifthOpening() {
        var asks = FeedbackAsks()
        opened(4, into: &asks)
        #expect(asks.due(child: false) == nil)
        asks.opened()
        #expect(asks.due(child: false) == .support)
    }

    // Unterstützung und Bewertung wechseln sich ab, jede fünfte Öffnung.
    @Test func supportAndReviewTakeTurns() {
        var asks = FeedbackAsks()
        var seen: [FeedbackAsks.Ask] = []
        for _ in 0..<20 {
            asks.opened()
            if let ask = asks.due(child: false) {
                seen.append(ask)
                asks.asked(ask)
            }
        }
        #expect(seen == [.support, .review, .support, .review])
    }

    // Eine Öffnung fragt nur einmal, auch wenn danach noch einmal nachgesehen wird.
    @Test func oneAskPerOpening() {
        var asks = FeedbackAsks()
        opened(5, into: &asks)
        asks.asked(.support)
        #expect(asks.due(child: false) == nil)
    }

    // „Später“ beendet nichts; erst ein Trinkgeld, dann bleibt nur noch die Bewertung.
    @Test func onlyATipEndsTheSupportRequest() {
        var asks = FeedbackAsks()
        opened(5, into: &asks)
        asks.asked(.support)
        asks.answered(.later)
        opened(5, into: &asks)
        #expect(asks.due(child: false) == .review)
        asks.asked(.review)
        opened(5, into: &asks)
        #expect(asks.due(child: false) == .support)
        asks.answered(.supported)
        #expect(asks.due(child: false) == .review)
        asks.asked(.review)
        opened(5, into: &asks)
        #expect(asks.due(child: false) == .review)
    }

    @Test func neverInAChildsProfile() {
        var asks = FeedbackAsks()
        opened(5, into: &asks)
        #expect(asks.due(child: true) == nil)
    }

    @Test func survivesBeingStored() throws {
        var asks = FeedbackAsks()
        opened(7, into: &asks)
        asks.asked(.support)
        asks.answered(.supported)
        let again = try JSONDecoder().decode(FeedbackAsks.self, from: JSONEncoder().encode(asks))
        #expect(again == asks)
    }

    // Gespeicherte Stände der früheren Fassung lassen sich noch lesen; gezählt wird neu.
    @Test func olderStateStillReads() throws {
        let old = #"{"firstUse":800000000,"moments":7,"reviewVersion":"1.0","supportDone":true}"#
        let asks = try JSONDecoder().decode(FeedbackAsks.self, from: Data(old.utf8))
        #expect(asks.opens == 0)
        var later = asks
        opened(5, into: &later)
        #expect(later.due(child: false) == .review)
    }
}
