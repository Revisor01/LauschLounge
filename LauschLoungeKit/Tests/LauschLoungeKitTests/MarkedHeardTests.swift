import Testing
@testable import LauschLoungeKit

@Suite("Als gehört markiert, während es im Player liegt")
struct MarkedHeardTests {
    // Eine pausierte, halb gehörte Folge blieb im Mini-Player und überschrieb die Markierung mit ihrer Position.
    @Test func pausedItemLeavesThePlayer() {
        #expect(MarkedHeard.action(isCurrent: true, isPlaying: false) == .clear)
    }

    @Test func playingItemPlaysOnWithoutUndoingTheMark() {
        #expect(MarkedHeard.action(isCurrent: true, isPlaying: true) == .keepPlaying)
    }

    @Test func otherItemsLeaveThePlayerAlone() {
        #expect(MarkedHeard.action(isCurrent: false, isPlaying: true) == .ignore)
        #expect(MarkedHeard.action(isCurrent: false, isPlaying: false) == .ignore)
    }
}
