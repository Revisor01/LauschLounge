import Foundation
import Testing
@testable import LauschLoungeKit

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

@Suite("Bilder-Speicher")
struct CacheTrimTests {
    private func file(_ name: String, _ bytes: Int64, _ day: Double) -> CacheTrim.File {
        CacheTrim.File(url: URL(filePath: "/c/\(name)"), bytes: bytes, used: Date(timeIntervalSince1970: day * 86_400))
    }

    @Test func underTheLimitNothingGoes() {
        #expect(CacheTrim.victims([file("a", 40, 1), file("b", 50, 2)], limit: 100).isEmpty)
    }

    @Test func oldestGoFirstDownToNineTenths() {
        let files = [file("neu", 50, 9), file("alt", 40, 1), file("mittel", 30, 5)]
        // 120 über 100: bis 90 löschen, also nur das älteste.
        #expect(CacheTrim.victims(files, limit: 100).map(\.lastPathComponent) == ["alt"])
        // Grenze 60: Ziel 54, es gehen alt und mittel.
        #expect(CacheTrim.victims(files, limit: 60).map(\.lastPathComponent) == ["alt", "mittel"])
    }

    @Test func noLimitKeepsEverything() {
        #expect(CacheTrim.victims([file("a", 1_000, 1)], limit: 0).isEmpty)
    }
}

@Suite("Medien-Infos")
struct MediaFactsTests {
    @Test func knownCodesHaveTheirNames() {
        #expect(MediaFacts.codecName(0x6161_6320) == "aac")
        #expect(MediaFacts.codecName(0x2E6D_7033) == "mp3")
        #expect(MediaFacts.codecName(0x666C_6163) == "flac")
        // Unbekannte Codes kommen als Text.
        #expect(MediaFacts.codecName(0x7465_7374) == "test")
    }

    @Test func containerComesFromThePathNotTheQuery() {
        #expect(MediaFacts.container(of: URL(string: "https://abs.example/api/items/1/file/2?token=abc")!) == nil)
        #expect(MediaFacts.container(of: URL(string: "https://abs.example/a/Buch.M4B?token=abc")!) == "m4b")
        #expect(MediaFacts.container(of: URL(filePath: "/x/folge.mp3")) == "mp3")
        #expect(MediaFacts.container(mime: "audio/mpeg") == "mp3")
        #expect(MediaFacts.container(mime: "audio/x-m4b; charset=binary") == "m4b")
        #expect(MediaFacts.container(mime: "text/html") == nil)
    }
}

@Suite("Tempo je Buch")
struct OwnSpeedsTests {
    @Test func bookKeepsItsSpeedUntilGivenBack() throws {
        var speeds = OwnSpeeds()
        #expect(speeds.speed(of: "abs://1") == nil)
        speeds.set(1.5, for: "abs://1")
        #expect(speeds.speed(of: "abs://1") == 1.5)
        #expect(speeds.speed(of: "abs://2") == nil)
        let back = try JSONDecoder().decode(OwnSpeeds.self, from: JSONEncoder().encode(speeds))
        #expect(back == speeds)
        speeds.set(nil, for: "abs://1")
        #expect(speeds.speed(of: "abs://1") == nil)
        speeds.set(0, for: "abs://1")
        #expect(speeds.speed(of: "abs://1") == nil)
    }
}

@Suite("Folge teilen")
struct EpisodeShareTests {
    private let episode = MediaItem(
        itemId: "e1", provider: "feed", name: "Folge", uri: "feed://x/e1", mediaType: .podcastEpisode,
        providerMappings: [ProviderMapping(itemId: "e1", providerDomain: "feed", providerInstance: "feed", url: "https://cdn.example/folge.mp3?src=rss")],
        details: ItemDetails(links: [ItemLink(type: ItemLink.chapters, url: "https://example/ch.json"), ItemLink(type: "website", url: "https://example/folge-1")])
    )

    @Test func pageIsTheWebsiteNotTheChapters() {
        #expect(EpisodeShare.page(of: episode)?.absoluteString == "https://example/folge-1")
    }

    @Test func audioAtTimeCarriesAFragment() {
        #expect(EpisodeShare.audio(of: episode, at: 754.6)?.absoluteString == "https://cdn.example/folge.mp3?src=rss#t=754")
        #expect(EpisodeShare.audio(of: episode, at: -3)?.absoluteString == "https://cdn.example/folge.mp3?src=rss#t=0")
    }

    @Test func localFilesAreNotShared() {
        let local = MediaItem(
            itemId: "e2", provider: "feed", name: "Lokal", uri: "feed://x/e2", mediaType: .podcastEpisode,
            providerMappings: [ProviderMapping(itemId: "e2", providerDomain: "feed", providerInstance: "feed", url: "file:///tmp/a.mp3")]
        )
        #expect(EpisodeShare.audio(of: local) == nil)
        #expect(EpisodeShare.page(of: local) == nil)
    }
}

@Suite("Bücherfilter")
struct BookFilterTests {
    private func book(_ id: String, language: String? = nil, genres: [String] = []) -> MediaItem {
        MediaItem(itemId: id, provider: "abs", name: id, uri: "abs://\(id)", mediaType: .audiobook, details: ItemDetails(genres: genres, language: language))
    }

    private var books: [MediaItem] {
        [book("a", language: "Deutsch", genres: ["Krimi"]), book("b", language: "deutsch", genres: ["Kinder", "Krimi"]),
         book("c", language: "English", genres: ["Fantasy"]), book("d")]
    }

    @Test func filtersCombine() {
        #expect(BookFilter(language: "Deutsch").apply(books, downloaded: []).map(\.itemId) == ["a", "b"])
        #expect(BookFilter(genre: "krimi").apply(books, downloaded: []).map(\.itemId) == ["a", "b"])
        #expect(BookFilter(downloadedOnly: true, genre: "Krimi").apply(books, downloaded: ["abs://b", "abs://c"]).map(\.itemId) == ["b"])
        #expect(BookFilter().apply(books, downloaded: []).count == 4)
        #expect(BookFilter().isActive == false)
    }

    @Test func choicesAreRankedAndMerged() {
        #expect(BookFilter.languages(books) == ["Deutsch", "English"])
        #expect(BookFilter.genres(books) == ["Krimi", "Fantasy", "Kinder"])
    }

    @Test func languageSurvivesTheDiskCache() throws {
        let item = book("x", language: "Deutsch")
        let back = try JSONDecoder().decode(MediaItem.self, from: JSONEncoder().encode(item))
        #expect(back.details.language == "Deutsch")
    }
}

@Suite("Weiter nach Unterbrechung")
struct InterruptionResumeTests {
    @Test func goesOnWhenTheSystemPausedAndAllowsIt() {
        var state = InterruptionResume()
        state.began()
        state.pausedBySystem()
        let goesOn = state.ended(mayResume: true)
        #expect(goesOn)
    }

    @Test func staysWhenTheSystemSaysNo() {
        var state = InterruptionResume()
        state.began()
        state.pausedBySystem()
        let goesOn = state.ended(mayResume: false)
        #expect(goesOn == false)
    }

    @Test func staysWhenTheListenerPausedThemselves() {
        var state = InterruptionResume()
        state.began()
        state.pausedBySystem()
        state.listenerActed()
        let goesOn = state.ended(mayResume: true)
        #expect(goesOn == false)
    }

    @Test func staysWhenNothingWasPlaying() {
        var state = InterruptionResume()
        state.began()
        let goesOn = state.ended(mayResume: true)
        #expect(goesOn == false)
    }

    @Test func onlyOnceEachInterruption() {
        var state = InterruptionResume()
        state.began()
        state.pausedBySystem()
        _ = state.ended(mayResume: true)
        let goesOn = state.ended(mayResume: true)
        #expect(goesOn == false)
    }
}

@Suite("Pause vor dem Weiterhören")
struct PauseMarkTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    @Test func aPauseIsMeasuredOnce() {
        var mark = PauseMark()
        mark.paused(at: start)
        mark.interruptionBegan()
        let first = mark.resumed(at: start.addingTimeInterval(600))
        #expect(first.pause == 600)
        #expect(first.interrupted == true)
        let second = mark.resumed(at: start.addingTimeInterval(700))
        #expect(second.pause == nil)
        #expect(second.interrupted == false)
    }

    @Test func withoutAPauseThereIsNothingToStepBackFrom() {
        var mark = PauseMark()
        let resumed = mark.resumed(at: start)
        #expect(resumed.pause == nil)
        #expect(resumed.interrupted == false)
    }

    @Test func aJumpToAChosenPlaceForgetsThePause() {
        var mark = PauseMark()
        mark.paused(at: start)
        mark.interruptionBegan()
        mark.jumped()
        let resumed = mark.resumed(at: start.addingTimeInterval(600))
        #expect(resumed.pause == nil)
        #expect(resumed.interrupted == false)
    }
}
