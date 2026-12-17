import Foundation
import Testing
@testable import LauschLoungeKit

struct PartTimelineTests {
    private let timeline = PartTimeline(starts: [0, 33658, 40452])

    @Test func locatesTheFileThatHoldsAMoment() {
        #expect(timeline.locate(0) == (0, 0))
        #expect(timeline.locate(100) == (0, 100))
        #expect(timeline.locate(33658) == (1, 0))
        #expect(timeline.locate(33700) == (1, 42))
        #expect(timeline.locate(50000) == (2, 9548))
    }

    @Test func momentsBeforeTheStartLandAtTheTop() {
        #expect(timeline.locate(-5) == (0, 0))
    }

    @Test func absoluteAddsTheStartOfTheFile() {
        #expect(timeline.absolute(part: 1, offset: 42) == 33700)
        #expect(timeline.absolute(part: 0, offset: 7) == 7)
        #expect(timeline.absolute(part: 9, offset: 1) == 40453)
    }

    @Test func anEmptyListIsOneFileFromZero() {
        let single = PartTimeline(starts: [])
        #expect(single.count == 1)
        #expect(single.locate(12) == (0, 12))
    }

    @Test func aLaterFileReportsEveryFewSecondsNotEachOne() {
        #expect(timeline.reportDue(part: 1, offset: 43, last: 33700, every: 15) == false)
        #expect(timeline.reportDue(part: 1, offset: 56, last: 33700, every: 15) == false)
        #expect(timeline.reportDue(part: 1, offset: 57, last: 33700, every: 15) == true)
        #expect(timeline.reportDue(part: 2, offset: 0, last: 40440, every: 15) == false)
    }

    @Test func theFirstFileReportsFromTheStartAndAfterAJumpBack() {
        #expect(timeline.reportDue(part: 0, offset: 14, last: -1, every: 15) == true)
        #expect(timeline.reportDue(part: 0, offset: 20, last: 10, every: 15) == false)
        #expect(timeline.reportDue(part: 0, offset: 5, last: 33700, every: 15) == true)
    }
}

struct LoadedRangeTests {
    let timeline = PartTimeline(starts: [0, 600, 1200])

    @Test func loadedStretchEndsWhereItsRangeEnds() {
        #expect(timeline.loaded(part: 1, offset: 30, ranges: [10...25, 28...140]) == 740)
    }

    @Test func stretchJustAheadAfterASeekCounts() {
        #expect(timeline.loaded(part: 0, offset: 100, ranges: [100.6...160]) == 160)
    }

    @Test func nothingLoadedAtThePlayingMomentGivesNil() {
        #expect(timeline.loaded(part: 2, offset: 50, ranges: [0...20, 60...90]) == nil)
        #expect(timeline.loaded(part: 0, offset: 5, ranges: []) == nil)
    }
}
