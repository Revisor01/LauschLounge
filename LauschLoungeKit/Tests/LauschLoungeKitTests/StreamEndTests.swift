import Testing
@testable import LauschLoungeKit

struct StreamEndTests {
    // Gemessen: der Stream lief bei 3099 s leer, ohne dass der Player das Ende meldete.
    @Test func aStreamRunningDryAtItsEndIsTheEnd() {
        #expect(StreamEnd.isNear(position: 3099, start: 0, end: 3120) == true)
        #expect(StreamEnd.isNear(position: 3120, start: 0, end: 3120) == true)
    }

    @Test func aStallInTheMiddleIsNoEnd() {
        #expect(StreamEnd.isNear(position: 1623, start: 0, end: 3120) == false)
        #expect(StreamEnd.isNear(position: 3050, start: 0, end: 3120) == false)
    }

    @Test func longFilesAllowTwoPercent() {
        #expect(StreamEnd.isNear(position: 35_280, start: 0, end: 36_000) == true)
        #expect(StreamEnd.isNear(position: 35_279, start: 0, end: 36_000) == false)
    }

    @Test func aFileOfSeveralIsMeasuredOnItsOwn() {
        #expect(StreamEnd.isNear(position: 1790, start: 1200, end: 1800) == true)
        #expect(StreamEnd.isNear(position: 1700, start: 1200, end: 1800) == false)
        #expect(StreamEnd.isNear(position: 1100, start: 1200, end: 1800) == false)
    }

    @Test func anUnknownLengthNeverEnds() {
        #expect(StreamEnd.isNear(position: 3099, start: 0, end: nil) == false)
        #expect(StreamEnd.isNear(position: 10, start: 0, end: 0) == false)
    }
}
