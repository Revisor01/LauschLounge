import Foundation
import Testing
@testable import LampionKit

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
}
