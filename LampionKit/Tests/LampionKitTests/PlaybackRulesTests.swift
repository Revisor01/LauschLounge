import Foundation
import Testing
@testable import LampionKit

@Suite("Wiedergaberegeln")
struct PlaybackRulesTests {
    private let chapters = [
        Chapter(position: 0, name: "Eins", start: 0, end: nil),
        Chapter(position: 1, name: "Zwei", start: 100, end: nil),
        Chapter(position: 2, name: "Drei", start: 250, end: nil),
    ]

    @Test func longerPausesStepFurtherBack() {
        #expect(AutoRewind.seconds(afterPause: 5) == 0)
        #expect(AutoRewind.seconds(afterPause: 60) == 3)
        #expect(AutoRewind.seconds(afterPause: 1_800) == 10)
        #expect(AutoRewind.seconds(afterPause: 7_200) == 20)
        #expect(AutoRewind.seconds(afterPause: 200_000) == 30)
    }

    @Test func rewindStaysInTheChapterAndSnapsToItsStart() {
        // Mitten im Kapitel: einfach zurück.
        #expect(AutoRewind.target(position: 180, back: 20, chapters: chapters) == 160)
        // Nah am Kapitelanfang: ab dem Anfang.
        #expect(AutoRewind.target(position: 110, back: 3, chapters: chapters) == 100)
        // Nie ins vorige Kapitel.
        #expect(AutoRewind.target(position: 120, back: 30, chapters: chapters) == 100)
        // Ohne Kapitel nicht unter null.
        #expect(AutoRewind.target(position: 5, back: 30, chapters: []) == 0)
    }

    @Test func quickTapsReachFurther() {
        var acceleration = SkipAcceleration()
        let start = Date(timeIntervalSince1970: 0)
        let factors = (0..<6).map { acceleration.factor(at: start.addingTimeInterval(Double($0) * 0.5)) }
        #expect(factors == [1, 1, 2, 2, 4, 4])
        // Nach einer Pause beginnt es von vorn.
        #expect(acceleration.factor(at: start.addingTimeInterval(10)) == 1)
    }

    @Test func sleepTimerFadesOverTheLastSeconds() {
        #expect(SleepFade.volume(secondsLeft: 30) == 1)
        #expect(SleepFade.volume(secondsLeft: 5) == 0.5)
        #expect(SleepFade.volume(secondsLeft: 0) == 0)
    }

    @Test func sleepTimerComesBackOnlyWithinFiveMinutes() {
        let end = Date(timeIntervalSince1970: 1_000)
        #expect(SleepRestart.applies(endedAt: end, resumedAt: end.addingTimeInterval(120)))
        #expect(SleepRestart.applies(endedAt: end, resumedAt: end.addingTimeInterval(301)) == false)
        #expect(SleepRestart.applies(endedAt: nil, resumedAt: end) == false)
    }

    @Test func nextAndPickedChapterAreSleepGoals() {
        #expect(SleepTimerGoal.endOfNextChapter.seconds(position: 50, duration: 400, chapters: chapters) == 200)
        #expect(SleepTimerGoal.endOfChapterAt(2).seconds(position: 50, duration: 400, chapters: chapters) == 350)
        // Ein Kapitel, das schon vorbei ist, ist kein Ziel.
        #expect(SleepTimerGoal.endOfChapterAt(0).seconds(position: 150, duration: 400, chapters: chapters) == nil)
        // Im letzten Kapitel gibt es kein nächstes.
        #expect(SleepTimerGoal.endOfNextChapter.seconds(position: 300, duration: 400, chapters: chapters) == nil)
    }

    @Test func chapterClockCountsWithinTheChapter() throws {
        let clock = try #require(ChapterClock.at(130, chapters: chapters, duration: 400))
        #expect(clock.elapsed == 30)
        #expect(clock.duration == 150)
        #expect(clock.number == 2)
        #expect(clock.count == 3)
        let last = try #require(ChapterClock.at(300, chapters: chapters, duration: 400))
        #expect(last.duration == 150)
        #expect(ChapterClock.at(10, chapters: [], duration: 400) == nil)
    }
}
