import Testing
@testable import LauschLoungeKit

@Suite("Zum nächsten oder vorigen Kapitel")
struct ChapterJumpTests {
    private let chapters = [0.0, 60, 300].enumerated().map { Chapter(position: $0 + 1, name: "K\($0 + 1)", start: $1, end: nil) }

    @Test func nextGoesToTheFollowingStart() {
        #expect(chapters.jump(from: 10, forward: true) == 60)
        #expect(chapters.jump(from: 60, forward: true) == 300)
        #expect(chapters.jump(from: 400, forward: true) == nil)
    }

    // Wie bei Musik: kurz nach dem Anfang geht es ein Kapitel zurück, sonst an den Anfang des laufenden.
    @Test func previousFirstReturnsToTheStartOfTheCurrent() {
        #expect(chapters.jump(from: 200, forward: false) == 60)
        #expect(chapters.jump(from: 62, forward: false) == 0)
        #expect(chapters.jump(from: 1, forward: false) == 0)
    }

    @Test func withoutChaptersThereIsNoJump() {
        #expect([Chapter]().jump(from: 10, forward: true) == nil)
        #expect([Chapter]().jump(from: 10, forward: false) == nil)
    }
}
