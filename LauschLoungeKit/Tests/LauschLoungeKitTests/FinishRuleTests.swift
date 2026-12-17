import Testing
@testable import LauschLoungeKit

struct FinishRuleTests {
    @Test func atTheEndOnlyTheEndCounts() {
        #expect(FinishRule.isFinished(position: 3599, duration: 3600, at: 100) == false)
        #expect(FinishRule.isFinished(position: 3600, duration: 3600, at: 100) == false)
    }

    @Test func fromTheChosenShareCountsAsFinished() {
        #expect(FinishRule.isFinished(position: 3420, duration: 3600, at: 95) == true)
        #expect(FinishRule.isFinished(position: 3419, duration: 3600, at: 95) == false)
        // Ten hours at 99 % leave six minutes, an hour of podcast thirty-six seconds.
        #expect(FinishRule.isFinished(position: 35_640, duration: 36_000, at: 99) == true)
        #expect(FinishRule.isFinished(position: 3563, duration: 3600, at: 99) == false)
    }

    @Test func unknownLengthOrOddShareNeverCounts() {
        #expect(FinishRule.isFinished(position: 10, duration: 0, at: 90) == false)
        #expect(FinishRule.isFinished(position: 10, duration: 100, at: 0) == false)
    }

    @Test func choicesRunFromTheEndDown() {
        #expect(FinishRule.choices == [100, 99, 98, 95, 90])
    }
}
