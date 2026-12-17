import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Hörbuch und Podcast")
struct SpokenWordTests {
    // Episode ohne Kapitel, Antwort von music/item_by_uri (2.10.15, 03.12.2026), Beschreibung gekürzt, Medienadressen ersetzt.
    private func episode() throws -> MediaItem {
        try JSONDecoder().decode(MediaItem.self, from: fixture("podcast_episode"))
    }

    // Auszug einer Episode mit Kapiteln aus music/podcasts/podcast_episodes; die Dauer ist angenommen.
    private func chapterEpisode() throws -> MediaItem {
        try JSONDecoder().decode(MediaItem.self, from: fixture("podcast_episode_chapters"))
    }

    private func book(_ id: String, name: String, author: String = "", duration: Double? = 1000, resume: Int? = nil, played: Bool? = nil) throws -> MediaItem {
        let json: JSONValue = [
            "item_id": .string(id), "provider": "library", "name": .string(name), "media_type": "audiobook",
            "uri": .string("library://audiobook/\(id)"), "authors": [.string(author)],
            "duration": duration.map { .number($0) } ?? .null,
            "resume_position_ms": resume.map { .number(Double($0)) } ?? .null,
            "fully_played": played.map { .bool($0) } ?? .null
        ]
        return try json.decode(MediaItem.self)
    }

    // MARK: Server-Antworten

    @Test func episodeFromServer() throws {
        let item = try episode()
        #expect(item.mediaType == .podcastEpisode)
        #expect(item.podcast?.name == "Das Politikteil")
        #expect(item.duration == 3735)
        #expect(item.details.chapters.isEmpty)
        #expect(item.details.links == [ItemLink(type: "website", url: "https://www.zeit.de/serie/das-politikteil")])
        #expect(item.released == Date(timeIntervalSince1970: 1_794_545_700))
        #expect(item.listeningState() == .finished)
        #expect(item.remainingSeconds() == nil)
    }

    @Test func episodeChaptersWithoutEnd() throws {
        let item = try chapterEpisode()
        let chapters = item.details.chapters
        #expect(chapters.map(\.name) == ["Intro", "Prolog", "LNP Salon"])
        #expect(chapters.map(\.start) == [0, 30, 511])
        #expect(chapters.map(\.end) == [nil, nil, nil])
        #expect(chapters.end(of: 0, duration: item.duration) == 30)
        #expect(chapters.end(of: 2, duration: item.duration) == 9000)
        #expect(item.listeningState() == .unplayed)
    }

    @Test func releaseDateWithoutTimeZone() throws {
        let json: JSONValue = ["item_id": "1", "provider": "library", "name": "x", "media_type": "audiobook",
                               "metadata": ["release_date": "2026-01-01T00:00:00"]]
        #expect(try json.decode(MediaItem.self).released == Date(timeIntervalSince1970: 1_767_225_600))
    }

    @Test func playerCarriesSleepTimer() throws {
        let json: JSONValue = ["player_id": "p1", "name": "Küche", "sleep_timer_expires_at": 1_796_333_258.5]
        #expect(try json.decode(Player.self).sleepTimerExpiresAt == 1_796_333_258.5)
        let none: JSONValue = ["player_id": "p1", "name": "Küche", "sleep_timer_expires_at": nil]
        #expect(try none.decode(Player.self).sleepTimerExpiresAt == nil)
    }

    // Ereignis nach music/mark_played, mitgeschnitten am 03.12.2026, Benutzerkennung ersetzt.
    @Test func playlogEvent() throws {
        let data: JSONValue = ["uri": "library://podcast/16", "media_type": "podcast", "fully_played": true,
                               "seconds_played": 0, "userid": "example"]
        let update = try data.decode(PlaylogUpdate.self)
        #expect(update.uri == "library://podcast/16")
        #expect(update.playState == PlayState(resumePositionMs: 0, fullyPlayed: true))
    }

    // MARK: Kapitel

    private let chapters = [
        Chapter(position: 1, name: "Eins", start: 0, end: 30.761),
        Chapter(position: 2, name: "Zwei", start: 30.761, end: 118.701),
        Chapter(position: 3, name: "Drei", start: 118.701, end: 200)
    ]

    @Test func currentChapter() {
        #expect(chapters.index(at: 0) == 0)
        #expect(chapters.index(at: 30.7) == 0)
        #expect(chapters.index(at: 30.761) == 1)
        #expect(chapters.current(at: 150)?.name == "Drei")
        #expect(chapters.index(at: 5000) == 2)
        #expect(chapters.index(at: -3) == 0)
        #expect([Chapter]().index(at: 10) == nil)
    }

    @Test func chapterMarkers() {
        let expected: [Double] = [30.761 / 200, 118.701 / 200]
        let markers: [Double] = chapters.markers(duration: 200)
        #expect(markers == expected)
        #expect(chapters.markers(duration: 100) == [0.30761])
        #expect(chapters.markers(duration: 0) == [])
    }

    @Test func snapping() {
        #expect(chapters.snapped(119.5, duration: 200) == 118.701)
        #expect(chapters.snapped(1.5, duration: 200) == 0)
        #expect(chapters.snapped(125, duration: 200) == 125)
        #expect([Chapter]().snapped(42, duration: 200) == 42)
    }

    // MARK: Schlaf-Timer

    @Test func sleepTimerSeconds() {
        #expect(SleepTimerGoal.minutes(15).seconds(position: 10, duration: 200, chapters: chapters) == 900)
        #expect(SleepTimerGoal.endOfChapter.seconds(position: 20, duration: 200, chapters: chapters) == 11)
        #expect(SleepTimerGoal.endOfChapter.seconds(position: 100, duration: 200, chapters: chapters, speed: 2) == 10)
        #expect(SleepTimerGoal.endOfChapter.seconds(position: 100, duration: 200, chapters: []) == nil)
        #expect(SleepTimerGoal.endOfItem.seconds(position: 50, duration: 200, chapters: [], speed: 1.5) == 100)
        #expect(SleepTimerGoal.endOfItem.seconds(position: 200, duration: 200, chapters: []) == nil)
        #expect(SleepTimerGoal.endOfItem.seconds(position: 5, duration: nil, chapters: []) == nil)
        #expect(SleepTimerGoal.minuteChoices == [5, 10, 15, 30, 45, 60])
    }

    // MARK: Hörstand

    @Test func listeningStates() throws {
        #expect(try book("1", name: "a").listeningState() == .unplayed)
        #expect(try book("1", name: "a", resume: 0, played: false).listeningState() == .unplayed)
        #expect(try book("1", name: "a", resume: 250_000).listeningState() == .inProgress(0.25))
        #expect(try book("1", name: "a", resume: 250_000, played: true).listeningState() == .finished)
        #expect(try book("1", name: "a", duration: nil, resume: 250_000).listeningState() == .inProgress(0))
        #expect(try book("1", name: "a", resume: 250_000).remainingSeconds() == 750)
        let item = try book("1", name: "a", resume: 250_000)
        #expect(item.listeningState(PlayState(resumePositionMs: 0, fullyPlayed: true)) == .finished)
        #expect(item.remainingSeconds(PlayState()) == 1000)
    }

    @Test func sameItemAcrossProviders() throws {
        let library = try JSONDecoder().decode(MediaItem.self, from: fixture("audiobook_item"))
        let mapping = try #require(library.providerMappings.first)
        let provider = MediaItem(itemId: mapping.itemId, provider: mapping.providerInstance, name: library.name,
                                 uri: "\(mapping.providerInstance)://audiobook/\(mapping.itemId)", mediaType: .audiobook)
        let other = MediaItem(itemId: "other", provider: mapping.providerInstance, name: "x", uri: "x://audiobook/other", mediaType: .audiobook)
        #expect(library.isSame(as: provider))
        #expect(provider.isSame(as: library))
        #expect(!library.isSame(as: other))
    }

    // MARK: Regal

    @Test func shelfSortAndFilter() throws {
        let items = [
            try book("3", name: "Zebra", author: "Berta", resume: 100_000),
            try book("2", name: "apfel 10", author: "Cäsar", played: true),
            try book("1", name: "Apfel 2", author: "Anton")
        ]
        #expect(ListeningShelf.arrange(items).map(\.itemId) == ["3", "2", "1"])
        #expect(ListeningShelf.arrange(items, sort: .title).map(\.itemId) == ["1", "2", "3"])
        #expect(ListeningShelf.arrange(items, sort: .author).map(\.itemId) == ["1", "3", "2"])
        #expect(ListeningShelf.arrange(items, filter: .inProgress).map(\.itemId) == ["3"])
        #expect(ListeningShelf.arrange(items, filter: .finished).map(\.itemId) == ["2"])
        #expect(ListeningShelf.arrange(items, filter: .unplayed).map(\.itemId) == ["1"])
        #expect(ListeningShelf.arrange(items, search: "apfel").map(\.itemId) == ["2", "1"])
        #expect(ListeningShelf.arrange(items, search: "cäs").map(\.itemId) == ["2"])
        let bibi = MediaItem(itemId: "b", provider: "abs", name: "Bibi Blocksberg und die Weihnachtsmänner", uri: "abs://b", mediaType: .audiobook)
        // Wörter in beliebiger Reihenfolge, auch im Hörbuch-Tab.
        #expect(ListeningShelf.arrange(items + [bibi], search: "Bibi weihnachtsmänner").map(\.itemId) == ["b"])
        let states = ["library://audiobook/1": PlayState(resumePositionMs: 0, fullyPlayed: true)]
        #expect(ListeningShelf.arrange(items, filter: .finished, states: states).map(\.itemId) == ["2", "1"])
        #expect(ListeningShelf.episodes(items, unplayedOnly: true).map(\.itemId) == ["3", "1"])
        #expect(ListeningShelf.episodes(items, unplayedOnly: false).count == 3)
    }

    @Test func shelfSortsByAgeLengthAndProgress() throws {
        let items = [
            try book("4", name: "Lang", duration: 90_000),
            try book("3", name: "Halb", duration: 2000, resume: 1_000_000),
            try book("2", name: "Fertig", duration: 500, played: true),
            try book("1", name: "Kurz angefangen", duration: 1000, resume: 100_000),
            try book("0", name: "Ohne Länge", duration: nil)
        ]
        #expect(ListeningShelf.arrange(items, sort: .oldest).map(\.itemId) == ["0", "1", "2", "3", "4"])
        #expect(ListeningShelf.arrange(items, sort: .shortest).map(\.itemId) == ["2", "1", "3", "4", "0"])
        #expect(ListeningShelf.arrange(items, sort: .longest).map(\.itemId) == ["4", "3", "1", "2", "0"])
        // Begonnene nach Fortschritt, dann Neue in Serverreihenfolge, Fertige zuletzt.
        #expect(ListeningShelf.arrange(items, sort: .progress).map(\.itemId) == ["3", "1", "4", "0", "2"])
    }

    // MARK: Shownotes

    @Test func showNotesParagraphsAndLinks() throws {
        let text = ShowNotes.attributed(#"<p>A&nbsp;<a href="https://x.example/a?b=1&amp;c=2">B</a> c.</p><p>D<br />E <i>f</i> <strong>g</strong></p>"#)
        #expect(String(text.characters) == "A\u{00A0}B c.\n\nD\nE f g")
        let links = text.runs.compactMap { run in run.link.map { (String(text[run.range].characters), $0.absoluteString) } }
        #expect(links.count == 1)
        #expect(links.first?.0 == "B")
        #expect(links.first?.1 == "https://x.example/a?b=1&c=2")
        let bold = text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map { String(text[$0.range].characters) }
        #expect(bold == ["g"])
        let italic = text.runs.filter { $0.inlinePresentationIntent == .emphasized }.map { String(text[$0.range].characters) }
        #expect(italic == ["f"])
    }

    @Test func showNotesFromRealEpisode() throws {
        let html = try #require(try episode().details.description)
        let plain = ShowNotes.plain(html)
        #expect(plain.hasPrefix("Europaweit gehen Schülerinnen und Studierende auf die Straßen"))
        #expect(plain.contains("versprechen scheint.\n\nBeginnt gerade"))
        #expect(plain.contains("Direktor des\u{00A0}Max-Planck-Instituts für Politik- und Sozialwissenschaft in Göttingen.\n\nNoch mehr Politikteil?"))
        #expect(plain.contains("der ZEIT.\n\nSeit dem 15.1.2025"))
        #expect(plain.hasSuffix("[ANZEIGE] Mehr hören? Hier geht's zum Angebot."))
        #expect(!plain.contains("<"))
        let urls = ShowNotes.attributed(html).runs.compactMap(\.link).map(\.absoluteString)
        #expect(urls == [
            "https://de.wikipedia.org/wiki/Max-Planck-Institut_f%C3%BCr_Politik-_und_Sozialwissenschaft",
            "https://www.zeit.de/newsletter/politikteil/index",
            "https://abo.zeit.de/podcast/?icode=01w0151k&utm_medium=audio"
        ])
    }

    @Test func showNotesListsAndImages() throws {
        let html = try #require(try chapterEpisode().details.description)
        #expect(ShowNotes.plain(html) == """
        Feedback zur Sendung?
        Schreibe uns einen Kommentar

        LNP Salon — Microsoft-Ausfall — Fun Facts

        Nach einer technisch bedingten Pause heute eine lange Sendung.

        • Linus Neumann
            • linus-neumann.de
            • @linuzifer@23.social
        """)
    }

    @Test func showNotesPlainTextAndOddInput() {
        #expect(ShowNotes.plain("Zeile eins\nZeile zwei &amp; drei") == "Zeile eins\nZeile zwei & drei")
        #expect(ShowNotes.plain("<ol><li>a</li><li>b</li></ol>") == "1. a\n2. b")
        #expect(ShowNotes.plain("<style>p{}</style><p>x</p><script>alert(1)</script>") == "x")
        #expect(ShowNotes.plain("a &#228;&#x20AC; &unknown; <b>b") == "a ä€ &unknown; b")
        #expect(ShowNotes.attributed(#"<a href="javascript:alert(1)">x</a>"#).runs.compactMap(\.link).isEmpty)
        #expect(ShowNotes.plain("") == "")
    }

    @Test func autoDownloadKeepsTheNewestUnfinished() {
        func episode(_ id: String, _ date: String?) -> MediaItem {
            MediaItem(itemId: id, provider: "feed", name: id, uri: id, mediaType: .podcastEpisode, details: ItemDetails(releaseDate: date))
        }
        let episodes = [
            episode("old", "2026-11-01"), episode("newest", "2026-12-03"), episode("heard", "2026-12-02"),
            episode("middle", "2026-11-20"), episode("undated", nil)
        ]
        let due = AutoDownload.due(episodes, keep: 2, isFinished: { $0.uri == "heard" }, isPresent: { $0.uri == "middle" })
        #expect(due.map(\.uri) == ["newest"])
        let three = AutoDownload.due(episodes, keep: 3, isFinished: { $0.uri == "heard" }, isPresent: { _ in false })
        #expect(three.map(\.uri) == ["newest", "middle"])
        #expect(AutoDownload.due(episodes, keep: 0, isFinished: { _ in false }, isPresent: { _ in false }).isEmpty)
    }

    // Als gehört markierte neueste Folgen dürfen keine älteren nachziehen; sonst lädt jede Markierung die nächstältere.
    @Test func autoDownloadDoesNotReachBackPastHeardEpisodes() {
        func episode(_ id: String, _ date: String) -> MediaItem {
            MediaItem(itemId: id, provider: "feed", name: id, uri: id, mediaType: .podcastEpisode, details: ItemDetails(releaseDate: date))
        }
        let episodes = [episode("neu", "2026-12-07"), episode("davor", "2026-12-05"), episode("alt", "2026-12-01")]
        let none = AutoDownload.due(episodes, keep: 1, isFinished: { $0.uri == "neu" }, isPresent: { _ in false })
        #expect(none.isEmpty)
        let one = AutoDownload.due(episodes, keep: 2, isFinished: { $0.uri == "neu" }, isPresent: { _ in false })
        #expect(one.map(\.uri) == ["davor"])
    }

    @Test func removalWaitsForTheChosenTime() {
        let heard = Date(timeIntervalSince1970: 1_000_000)
        let day = 86_400.0
        #expect(RemovalPolicy.never.isDue(finished: true, heard: heard, now: heard + 400 * day) == false)
        #expect(RemovalPolicy.whenHeard.isDue(finished: true, heard: nil) == true)
        #expect(RemovalPolicy.whenHeard.isDue(finished: false, heard: heard) == false)
        #expect(RemovalPolicy.daysAfterHeard(7).isDue(finished: true, heard: heard, now: heard + 6.9 * day) == false)
        #expect(RemovalPolicy.daysAfterHeard(7).isDue(finished: true, heard: heard, now: heard + 7 * day) == true)
        #expect(RemovalPolicy.daysAfterHeard(7).isDue(finished: true, heard: nil, now: heard + 70 * day) == false)
    }

    @Test func aPodcastFollowsTheGeneralSettingsUntilItHasItsOwn() throws {
        var settings = PodcastSettings()
        #expect(settings.isDefault)
        #expect(settings.keep(general: 3) == 3)
        #expect(settings.removal(general: .whenHeard) == .whenHeard)
        settings.keep = 0
        settings.removal = .daysAfterHeard(30)
        #expect(settings.keep(general: 3) == 0)
        #expect(settings.removal(general: .whenHeard) == .daysAfterHeard(30))
        let stored = try JSONDecoder().decode(PodcastSettings.self, from: JSONEncoder().encode(settings))
        #expect(stored == settings)
    }

    @Test func aPodcastsOwnPlayingChoicesAreKept() throws {
        var settings = PodcastSettings()
        settings.speed = 1.5
        settings.skipIntro = 45
        settings.finishAt = 95
        settings.oldestFirst = true
        settings.skipOutro = 30
        settings.pinned = true
        settings.notify = true
        #expect(settings.isDefault == false)
        let stored = try JSONDecoder().decode(PodcastSettings.self, from: JSONEncoder().encode(settings))
        #expect(stored == settings)
        #expect(stored.speed == 1.5)
        #expect(stored.skipIntro == 45)
        #expect(stored.finishAt == 95)
        #expect(stored.oldestFirst == true)
        #expect(stored.skipOutro == 30)
        #expect(stored.pinned == true)
        #expect(stored.notify == true)
    }

    @Test func secondsBeforeTheEndFromEarlierVersionsAreDropped() throws {
        let old = Data(#"{"keep":2,"finishLeeway":300}"#.utf8)
        let settings = try JSONDecoder().decode(PodcastSettings.self, from: old)
        #expect(settings.keep == 2)
        #expect(settings.finishAt == nil)
    }

    @Test func settingsStoredBeforeTheNewChoicesStillRead() throws {
        let old = Data(#"{"keep":2}"#.utf8)
        let settings = try JSONDecoder().decode(PodcastSettings.self, from: old)
        #expect(settings.keep == 2)
        #expect(settings.speed == nil)
        #expect(settings.skipIntro == nil)
        #expect(settings.finishAt == nil)
        #expect(settings.oldestFirst == nil)
        #expect(settings.skipOutro == nil)
        #expect(settings.pinned == nil)
        #expect(settings.notify == nil)
    }

    @Test func outroEndsTheEpisodeOnlyInsideItsStretch() {
        #expect(PodcastSettings.reachesOutro(position: 1771, duration: 1800, outro: 30) == true)
        #expect(PodcastSettings.reachesOutro(position: 1769, duration: 1800, outro: 30) == false)
        #expect(PodcastSettings.reachesOutro(position: 1790, duration: 1800, outro: nil) == false)
        // Short pieces play through rather than ending almost at once.
        #expect(PodcastSettings.reachesOutro(position: 40, duration: 50, outro: 30) == false)
    }

    @Test func startedEpisodesComeLastHeardFirst() {
        func episode(_ id: String, ms: Int, duration: Double = 1000) -> MediaItem {
            MediaItem(itemId: id, provider: "feed", name: id, uri: id, mediaType: .podcastEpisode, duration: duration)
        }
        let items = [episode("a", ms: 100_000), episode("b", ms: 0), episode("c", ms: 300_000), episode("d", ms: 50_000), episode("e", ms: 900_000)]
        let states: [String: PlayState] = [
            "a": PlayState(resumePositionMs: 100_000, fullyPlayed: false),
            "c": PlayState(resumePositionMs: 300_000, fullyPlayed: false),
            "d": PlayState(resumePositionMs: 50_000, fullyPlayed: false),
            "e": PlayState(resumePositionMs: 0, fullyPlayed: true),
        ]
        let heard: [String: Date] = ["a": Date(timeIntervalSince1970: 10), "c": Date(timeIntervalSince1970: 30)]
        let started = ListeningShelf.started(items, states: states, lastHeard: heard)
        #expect(started.map(\.uri) == ["c", "a", "d"])
        #expect(ListeningShelf.started(items, states: states, lastHeard: heard, limit: 1).map(\.uri) == ["c"])
    }
}
