import Testing
@testable import LampionKit

struct FinishRuleTests {
    @Test func withoutLeewayOnlyTheEndCounts() {
        #expect(FinishRule.isFinished(position: 3599, duration: 3600, leeway: 0) == false)
        #expect(FinishRule.isFinished(position: 3600, duration: 3600, leeway: 0) == false)
    }

    @Test func insideTheLeewayCountsAsFinished() {
        #expect(FinishRule.isFinished(position: 3540, duration: 3600, leeway: 60) == true)
        #expect(FinishRule.isFinished(position: 3539, duration: 3600, leeway: 60) == false)
    }

    @Test func unknownOrShortLengthNeverCounts() {
        #expect(FinishRule.isFinished(position: 10, duration: 0, leeway: 60) == false)
        // A piece shorter than twice the leeway would count from the start, so it waits for the real end.
        #expect(FinishRule.isFinished(position: 5, duration: 100, leeway: 60) == false)
        #expect(FinishRule.isFinished(position: 70, duration: 100, leeway: 60) == false)
    }
}
