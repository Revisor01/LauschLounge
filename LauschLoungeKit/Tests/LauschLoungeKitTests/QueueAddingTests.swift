import Testing
@testable import LauschLoungeKit

struct QueueAddingTests {
    private struct Title: Identifiable, Equatable { let id: Int }

    private func add(_ ids: [Int], to queue: [Int], current: Int, next: Bool) -> ([Int], Int) {
        let result = QueueAdding.adding(ids.map(Title.init), to: queue.map(Title.init), current: current, next: next)
        return (result.queue.map(\.id), result.current)
    }

    // Album ab Titel 4 gestartet: Titel 1 steht schon in der Reihe, ist aber übersprungen.
    @Test func aSkippedTitleComesBack() {
        #expect(add([1], to: [1, 2, 3, 4], current: 3, next: false) == ([2, 3, 4, 1], 2))
        #expect(add([1], to: [1, 2, 3, 4], current: 2, next: true) == ([2, 3, 1, 4], 1))
    }

    @Test func newTitlesGoNextOrLast() {
        #expect(add([8, 9], to: [1, 2, 3], current: 0, next: true) == ([1, 8, 9, 2, 3], 0))
        #expect(add([8, 9], to: [1, 2, 3], current: 0, next: false) == ([1, 2, 3, 8, 9], 0))
    }

    @Test func aTitleStillToComeMovesUpButNotBack() {
        #expect(add([3], to: [1, 2, 3], current: 0, next: true) == ([1, 3, 2], 0))
        #expect(add([2], to: [1, 2, 3], current: 0, next: false) == ([1, 2, 3], 0))
    }

    @Test func theCurrentTitleStaysAndNothingDoubles() {
        #expect(add([2], to: [1, 2, 3], current: 1, next: true) == ([1, 2, 3], 1))
        #expect(add([8, 8], to: [1, 2, 3], current: 1, next: false) == ([1, 2, 3, 8], 1))
    }
}
