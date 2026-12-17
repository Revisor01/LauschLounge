import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("NowPlayingSnapshot")
struct NowPlayingSnapshotTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func snapshot(_ state: PlaybackState, at elapsed: Double, time: Double, duration: Double? = 200) -> NowPlayingSnapshot {
        NowPlayingSnapshot(
            playerId: "phone", queueId: "phone", playerName: "LauschLounge", title: "Titel", subtitle: "Künstler",
            state: state, elapsed: elapsed, duration: duration, updatedAt: start.addingTimeInterval(time)
        )
    }

    @Test func playingOnAsExpectedIsNoChange() {
        let before = snapshot(.playing, at: 10, time: 0)
        #expect(!snapshot(.playing, at: 40, time: 30).differsVisibly(from: before))
        #expect(!snapshot(.playing, at: 42, time: 30).differsVisibly(from: before))
    }

    @Test func aJumpWhilePlayingIsAChange() {
        let before = snapshot(.playing, at: 10, time: 0)
        #expect(snapshot(.playing, at: 120, time: 30).differsVisibly(from: before))
        #expect(snapshot(.playing, at: 5, time: 30).differsVisibly(from: before))
    }

    @Test func aJumpWhilePausedIsAChange() {
        let before = snapshot(.paused, at: 10, time: 0)
        #expect(!snapshot(.paused, at: 10, time: 60).differsVisibly(from: before))
        #expect(snapshot(.paused, at: 90, time: 60).differsVisibly(from: before))
    }

    @Test func aNewLengthIsAChange() {
        let before = snapshot(.playing, at: 10, time: 0)
        #expect(snapshot(.playing, at: 10, time: 0, duration: 300).differsVisibly(from: before))
        #expect(snapshot(.playing, at: 10, time: 0).differsVisibly(from: nil))
    }

    @Test func progressAtAMoment() {
        let playing = snapshot(.playing, at: 10, time: 0)
        #expect(playing.position(at: start.addingTimeInterval(30)) == 40)
        #expect(playing.position(at: start.addingTimeInterval(500)) == 200)
        #expect(snapshot(.paused, at: 10, time: 0).position(at: start.addingTimeInterval(30)) == 10)
        #expect(playing.startedAt == start.addingTimeInterval(-10))
    }
}
