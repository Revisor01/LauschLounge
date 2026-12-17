import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("ScrobbleRule")
struct ScrobbleRuleTests {
    @Test func halfOfAShortTrack() {
        #expect(ScrobbleRule.counts(duration: 200, heard: 100) == true)
        #expect(ScrobbleRule.counts(duration: 200, heard: 99) == false)
    }

    @Test func fourMinutesOfALongOne() {
        #expect(ScrobbleRule.counts(duration: 1200, heard: 240) == true)
        #expect(ScrobbleRule.counts(duration: 1200, heard: 239) == false)
    }

    @Test func tooShortOrUnknownNeverCounts() {
        #expect(ScrobbleRule.counts(duration: 30, heard: 30) == false)
        #expect(ScrobbleRule.counts(duration: 31, heard: 31) == true)
        #expect(ScrobbleRule.counts(duration: nil, heard: 600) == false)
    }
}
