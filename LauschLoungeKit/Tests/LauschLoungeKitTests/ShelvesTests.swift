import Foundation
import Testing
@testable import LauschLoungeKit


private func json(_ name: String) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: fixture(name))
}

private func book(_ id: Int, finished: Bool = false, resumeMs: Int? = nil) -> MediaItem {
    MediaItem(
        itemId: "\(id)", provider: "library", name: "Folge \(id) | Reihe \(id)", uri: "library://audiobook/\(id)",
        mediaType: .audiobook, duration: 3600, resumePositionMs: resumeMs, fullyPlayed: finished
    )
}

@Suite("Reihen, Podcast-Feed und Zwischenspeicher")
struct ShelvesTests {
    @Test func mediaItemSurvivesEncoding() throws {
        let items = try ["podcast_episode_chapters", "audiobook_item", "podcast_episode"].map {
            try JSONDecoder().decode(MediaItem.self, from: fixture($0))
        }
        let again = try JSONDecoder().decode([MediaItem].self, from: JSONEncoder().encode(items))
        #expect(again == items)
        #expect(again[1].authors.isEmpty == false)
        #expect(again.first?.details.chapters.isEmpty == false)
    }

    @Test func diskCacheRoundTripAndClear() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "lampion-cache-\(UUID().uuidString)")
        let cache = DiskCache(directory: directory)
        let items = [book(1), book(2, finished: true)]
        #expect(cache.load([MediaItem].self, key: "audiobooks") == nil)
        cache.save(items, key: "audiobooks")
        #expect(cache.load([MediaItem].self, key: "audiobooks") == items)
        cache.clear()
        #expect(cache.load([MediaItem].self, key: "audiobooks") == nil)
    }

    @Test func cacheFolderDependsOnServer() {
        let a = DiskCache.forServer(ServerAddress(baseURL: URL(string: "http://one.example:8095")!))
        let b = DiskCache.forServer(ServerAddress(baseURL: URL(string: "http://two.example:8095")!))
        #expect(a.directory != b.directory)
        #expect(a.directory.lastPathComponent == "http___one_example_8095")
    }

    // Antworten von music/browse am 04.12.2026 gegen 2.10.15 mit Audiobookshelf mitgeschnitten.

    @Test func continueSeriesPicksBookInProgressOrNextAfterLastFinished() {
        let done = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2, finished: true), book(3), book(4)])
        let skipped = AudiobookSeries(id: "b", name: "B", books: [book(5), book(6, finished: true), book(7, finished: true), book(8)])
        let running = AudiobookSeries(id: "c", name: "C", books: [book(9, finished: true), book(10, resumeMs: 60_000), book(11)])
        let fresh = AudiobookSeries(id: "d", name: "D", books: [book(12), book(13)])
        let complete = AudiobookSeries(id: "e", name: "E", books: [book(14, finished: true)])
        let next = SeriesShelf.continuing([done, skipped, running, fresh, complete])
        #expect(next.map(\.itemId) == ["3", "8", "10"])
    }

    // Bewusst „Reihe abspielen“: alle ungehörten Bücher in Reihenfolge, begonnene eingeschlossen.
    @Test func seriesRowLeavesOutHeardBooks() {
        let series = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2, resumeMs: 60_000), book(3), book(4, finished: true), book(5)])
        #expect(SeriesShelf.playRow(series).map(\.itemId) == ["2", "3", "5"])
        let states = ["library://audiobook/3": PlayState(resumePositionMs: 0, fullyPlayed: true)]
        #expect(SeriesShelf.playRow(series, states: states).map(\.itemId) == ["2", "5"])
    }

    @Test func continueSeriesFollowsLiveStates() {
        let series = AudiobookSeries(id: "a", name: "A", books: [book(1), book(2)])
        #expect(SeriesShelf.continuing([series]).isEmpty)
        let states = ["library://audiobook/1": PlayState(resumePositionMs: 0, fullyPlayed: true)]
        #expect(SeriesShelf.continuing([series], states: states).map(\.itemId) == ["2"])
    }

    @Test func continueSeriesPutsTheSeriesHeardLastFirst() {
        let older = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2)])
        let newer = AudiobookSeries(id: "b", name: "B", books: [book(3, finished: true), book(4)])
        let never = AudiobookSeries(id: "c", name: "C", books: [book(5, finished: true), book(6)])
        let heard = [
            "library://audiobook/1": Date(timeIntervalSince1970: 1_000),
            "library://audiobook/3": Date(timeIntervalSince1970: 2_000),
        ]
        #expect(SeriesShelf.continuing([older, never, newer], lastHeard: heard).map(\.itemId) == ["4", "2", "6"])
    }

    @Test func continueSeriesCountsTheLatestBookOfASeries() {
        let first = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2, finished: true), book(3)])
        let second = AudiobookSeries(id: "b", name: "B", books: [book(4, finished: true), book(5)])
        let heard = [
            "library://audiobook/1": Date(timeIntervalSince1970: 1_000),
            "library://audiobook/2": Date(timeIntervalSince1970: 3_000),
            "library://audiobook/4": Date(timeIntervalSince1970: 2_000),
        ]
        #expect(SeriesShelf.continuing([second, first], lastHeard: heard).map(\.itemId) == ["3", "5"])
    }

    @Test func continueSeriesWithoutTimesKeepsItsOrder() {
        let first = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2)])
        let second = AudiobookSeries(id: "b", name: "B", books: [book(3, finished: true), book(4)])
        #expect(SeriesShelf.continuing([first, second], lastHeard: [:]).map(\.itemId) == ["2", "4"])
    }

    @Test func aSeriesInProgressShowsItsFirstBookBegunAndLeads() {
        let darkMaine = AudiobookSeries(id: "d", name: "Dark Maine", books: [book(1, finished: true), book(4, finished: true), book(5, resumeMs: 1_800_000), book(6, resumeMs: 180_000), book(7)])
        let sherlock = AudiobookSeries(id: "s", name: "Sherlock", books: [book(16, finished: true), book(17, resumeMs: 1_200_000), book(18)])
        let monday = Date(timeIntervalSince1970: 1_000_000)
        var heard = ["library://audiobook/5": monday, "library://audiobook/6": monday.addingTimeInterval(600)]
        #expect(SeriesShelf.continuing([sherlock, darkMaine], lastHeard: heard).map(\.itemId) == ["5", "17"])
        heard["library://audiobook/17"] = monday.addingTimeInterval(3_600)
        let shelf = SeriesShelf.continuing([sherlock, darkMaine], lastHeard: heard)
        #expect(shelf.map(\.itemId) == ["17", "5"])
        #expect(shelf.map(\.resumePositionMs) == [1_200_000, 1_800_000])
    }

    @Test func aSeriesNotHeardForLongerThanChosenLeaves() {
        let old = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2)])
        let recent = AudiobookSeries(id: "b", name: "B", books: [book(3, resumeMs: 60_000)])
        let unknown = AudiobookSeries(id: "c", name: "C", books: [book(5, finished: true), book(6)])
        let now = Date(timeIntervalSince1970: 100 * 86_400)
        let heard = [
            "library://audiobook/1": now.addingTimeInterval(-9 * 7 * 86_400),
            "library://audiobook/3": now.addingTimeInterval(-86_400),
        ]
        #expect(SeriesShelf.continuing([old, recent, unknown], lastHeard: heard, keepWeeks: 8, now: now).map(\.itemId) == ["3", "6"])
        #expect(SeriesShelf.continuing([old, recent, unknown], lastHeard: heard, keepWeeks: 16, now: now).map(\.itemId) == ["3", "2", "6"])
        #expect(SeriesShelf.continuing([old, recent, unknown], lastHeard: heard, keepWeeks: 0, now: now).map(\.itemId) == ["3", "2", "6"])
    }

    @Test func continueSeriesLeavesOutHiddenSeries() {
        let first = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2)])
        let second = AudiobookSeries(id: "b", name: "B", books: [book(3, finished: true), book(4)])
        #expect(SeriesShelf.continuing([first, second], hidden: ["a"]).map(\.itemId) == ["4"])
        #expect(SeriesShelf.continuing([first, second], hidden: []).map(\.itemId) == ["2", "4"])
    }

    @Test func heardCountsFinishedBooksOfASeries() {
        let series = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2), book(3)])
        #expect(SeriesShelf.heard(series) == 1)
        // Ein live gemeldeter Stand zählt mit, ein angefangenes Buch nicht.
        let states = ["library://audiobook/2": PlayState(resumePositionMs: 0, fullyPlayed: true),
                      "library://audiobook/3": PlayState(resumePositionMs: 60_000, fullyPlayed: false)]
        #expect(SeriesShelf.heard(series, states: states) == 2)
        #expect(SeriesShelf.heard(AudiobookSeries(id: "b", name: "B", books: [])) == 0)
    }

    @Test func storedListStaysWhileTheFirstPageMatches() {
        let stored = (1...5).map { book($0) }
        #expect(StoredList.stillValid(stored, firstPage: Array(stored.prefix(3))))
        #expect(!StoredList.stillValid(stored, firstPage: [book(9)] + stored.prefix(2)))
        #expect(!StoredList.stillValid([], firstPage: []))
        #expect(!StoredList.stillValid(Array(stored.prefix(2)), firstPage: stored))
    }

    @Test func bookTitleWithoutSeries() {
        #expect(book(3).bookTitle == "Folge 3")
        #expect(MediaItem(itemId: "1", provider: "library", name: "Ohne Reihe", uri: "x", mediaType: .audiobook).bookTitle == "Ohne Reihe")
    }

    // Folgen von music/podcasts/podcast_episodes am 04.12.2026 gegen 2.10.15 mitgeschnitten.
    @Test func feedOrdersByReleaseDate() throws {
        let real = try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
        #expect(real.count == 3)
        let shuffled = [real[2], real[0], real[1]]
        let other = MediaItem(itemId: "x", provider: "library", name: "Neu", uri: "library://podcast_episode/x", mediaType: .podcastEpisode)
        let feed = ["1": shuffled, "2": [other]]
        #expect(EpisodeFeed.all(feed).map(\.name) == real.map(\.name) + ["Neu"])
        #expect(EpisodeFeed.latest(feed).map(\.name) == [real[0].name, "Neu"])
        #expect(EpisodeFeed.trimmed(shuffled).map(\.name) == real.map(\.name))
        #expect(EpisodeFeed.playlist(real).map(\.name) == [real[1].name, real[2].name])
    }

    @Test func newListDropsWhatWasHeardOnThisDevice() throws {
        let real = try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
        // Heard here a moment ago, before the server's list knows it; and one marked unplayed again.
        let states = [real[1].uri: PlayState(resumePositionMs: 0, fullyPlayed: true),
                      real[0].uri: PlayState(resumePositionMs: 0, fullyPlayed: false)]
        #expect(EpisodeFeed.playlist(real, states: states).map(\.name) == [real[0].name, real[2].name])
    }

    @Test func allUnplayedKeepsEveryUnheardEpisodeOfEveryShow() throws {
        let real = try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
        let other = MediaItem(itemId: "x", provider: "library", name: "Neu", uri: "library://podcast_episode/x", mediaType: .podcastEpisode)
        let feed = ["1": [real[2], real[0], real[1]], "2": [other]]
        // Die neueste Folge der ersten Sendung ist gehört; die älteren bleiben, anders als bei den neuen Folgen.
        let states = [real[0].uri: PlayState(resumePositionMs: 0, fullyPlayed: true)]
        #expect(EpisodeFeed.playlist(EpisodeFeed.latest(feed), states: states).map(\.name) == ["Neu"])
        #expect(EpisodeFeed.playlist(EpisodeFeed.all(feed), states: states).map(\.name) == [real[1].name, real[2].name, "Neu"])
    }

    // Angefangene Folgen bleiben unter „Aktuell“, auch ältere, die nicht mehr die neueste ihrer Sendung sind.
    @Test func currentKeepsStartedEpisodesOfAnyAge() throws {
        let real = try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
        let other = MediaItem(itemId: "x", provider: "library", name: "Neu", uri: "library://podcast_episode/x", mediaType: .podcastEpisode)
        let feed = ["1": [real[2], real[0], real[1]], "2": [other]]
        let started = [real[2].uri: PlayState(resumePositionMs: 60_000, fullyPlayed: false)]
        // real[1] ist laut Server angefangen, real[0] gehört.
        #expect(EpisodeFeed.current(latest: EpisodeFeed.latest(feed), all: EpisodeFeed.all(feed), states: started).map(\.name) == [real[1].name, real[2].name, "Neu"])
        #expect(EpisodeFeed.current(latest: EpisodeFeed.latest(feed), all: EpisodeFeed.all(feed)).map(\.name) == [real[1].name, "Neu"])
    }

    // Die neueste Folge, angefangen, steht nur einmal in der Liste.
    @Test func currentListsAStartedNewestEpisodeOnce() throws {
        let real = try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
        let feed = ["1": real]
        let started = [real[0].uri: PlayState(resumePositionMs: 60_000, fullyPlayed: false)]
        #expect(EpisodeFeed.current(latest: EpisodeFeed.latest(feed), all: EpisodeFeed.all(feed), states: started).map(\.name) == [real[0].name, real[1].name])
    }

    @Test func folderSizeCountsNestedFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lampion-size-\(UUID().uuidString)")
        #expect(FolderSize.bytes(at: folder) == 0)
        try FileManager.default.createDirectory(at: folder.appending(path: "inner"), withIntermediateDirectories: true)
        try Data(count: 1000).write(to: folder.appending(path: "a.json"))
        try Data(count: 2345).write(to: folder.appending(path: "inner/b.bin"))
        #expect(FolderSize.bytes(at: folder) == 3345)
        let cache = DiskCache(directory: folder)
        #expect(cache.size == 3345)
        cache.clear()
        #expect(cache.size == 0)
    }

    @Test func mixTakesSourcesInTurns() {
        let plex = (1...5).map { book($0) }
        let spotify = [book(10), book(11), book(2)]
        let mixed = ShelfMix.alternating([plex, spotify], limit: 6)
        #expect(mixed.map(\.itemId) == ["1", "10", "2", "11", "3", "4"])
        #expect(ShelfMix.alternating([plex, []], limit: 3).map(\.itemId) == ["1", "2", "3"])
        #expect(ShelfMix.alternating([], limit: 3).isEmpty)
    }

    @Test func releaseDateFormats() throws {
        func date(_ raw: String) throws -> Date? {
            let data = try JSONEncoder().encode(["item_id": "1", "name": "x", "media_type": "podcast_episode"].merging([:]) { a, _ in a })
            var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            object["metadata"] = ["release_date": raw]
            let item = try JSONDecoder().decode(MediaItem.self, from: JSONSerialization.data(withJSONObject: object))
            return EpisodeFeed.releaseDate(item)
        }
        #expect(try date("2026-12-01T14:30:00+00:00") == Date(timeIntervalSince1970: 1_796_135_400))
        #expect(try date("2026-12-01T14:30:00.500+00:00") == Date(timeIntervalSince1970: 1_796_135_400.5))
        #expect(try date("2026-12-01T14:30:00") != nil)
        #expect(try date("kein Datum") == nil)
    }

    @Test func sourcesFollowOneAnotherAndDuplicatesGo() {
        func item(_ uri: String) -> MediaItem { MediaItem(itemId: uri, provider: "x", name: uri, uri: uri, mediaType: .album) }
        let plex = [item("p1"), item("p2"), item("shared")]
        let spotify = [item("s1"), item("shared"), item("s2")]
        #expect([plex, spotify].sequenced.map(\.uri) == ["p1", "p2", "shared", "s1", "s2"])
        #expect([[MediaItem]]().sequenced.isEmpty)
    }

    @Test func sizeOfASingleFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "folge.mp3")
        try Data(count: 1234).write(to: file)
        try Data(count: 66).write(to: folder.appending(path: "andere.mp3"))
        #expect(FolderSize.bytes(at: file) == 1234)
        #expect(FolderSize.bytes(at: folder) == 1300)
        #expect(FolderSize.bytes(at: folder.appending(path: "fehlt.mp3")) == 0)
    }
}


