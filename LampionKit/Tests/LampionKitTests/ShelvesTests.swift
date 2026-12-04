import Foundation
import Testing
@testable import LampionKit

/// Answers each command, and each browse path, with its own value.
private final class RoutingSender: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [String] = []
    let answers: [String: JSONValue]

    init(_ answers: [String: JSONValue]) { self.answers = answers }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        var key = command
        if case .string(let path)? = args["path"] { key += " " + path }
        lock.withLock { calls.append(key) }
        guard let answer = answers[key] else { throw MAError.unexpectedResponse }
        return answer
    }

    var browsed: [String] { lock.withLock { calls.filter { $0.hasPrefix("music/browse") } } }
}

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
    @Test func seriesFromBrowseTree() async throws {
        let library = "audiobookshelf--example://lb 4f0124b2-527d-4e2e-8002-b1a1b76c5bae"
        let list = try json("browse_series_list")
        guard case .array(let folders) = list, case .string(let firstPath)? = folders[1]["path"],
              case .string(let secondPath)? = folders[2]["path"] else { Issue.record("fixture"); return }
        let sender = RoutingSender([
            "providers": try json("music_providers"),
            "music/browse audiobookshelf--example://": [["item_id": "lb", "provider": "audiobookshelf--example", "name": "Bibliothek", "media_type": "folder", "path": .string(library)]],
            "music/browse \(library)/s": list,
            "music/browse \(firstPath)": try json("browse_series_books"),
            "music/browse \(secondPath)": [],
        ])
        let series = try await MAClient(sender: sender).audiobookSeries().series
        #expect(series.map(\.name) == ["Aeternum"])
        #expect(series[0].books.map(\.uri) == ["library://audiobook/2087"])
        #expect(series[0].books[0].bookTitle == "Aeternum")
        #expect(sender.browsed.count == 4)
    }

    @Test func continueSeriesPicksNextAfterLastFinished() {
        let done = AudiobookSeries(id: "a", name: "A", books: [book(1, finished: true), book(2, finished: true), book(3), book(4)])
        let skipped = AudiobookSeries(id: "b", name: "B", books: [book(5), book(6, finished: true), book(7, finished: true), book(8)])
        let running = AudiobookSeries(id: "c", name: "C", books: [book(9, finished: true), book(10, resumeMs: 60_000), book(11)])
        let fresh = AudiobookSeries(id: "d", name: "D", books: [book(12), book(13)])
        let complete = AudiobookSeries(id: "e", name: "E", books: [book(14, finished: true)])
        let next = SeriesShelf.continuing([done, skipped, running, fresh, complete])
        #expect(next.map(\.itemId) == ["3", "8"])
    }

    @Test func continueSeriesFollowsLiveStates() {
        let series = AudiobookSeries(id: "a", name: "A", books: [book(1), book(2)])
        #expect(SeriesShelf.continuing([series]).isEmpty)
        let states = ["library://audiobook/1": PlayState(resumePositionMs: 0, fullyPlayed: true)]
        #expect(SeriesShelf.continuing([series], states: states).map(\.itemId) == ["2"])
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
}

/// Answers the count and every page of the shelf by its offset.
private final class ShelfSender: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var offsets: [Int] = []
    let total: Int

    init(total: Int) { self.total = total }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        if command == "music/audiobooks/count" { return .number(Double(total)) }
        guard case .number(let offset)? = args["offset"], case .number(let limit)? = args["limit"] else { throw MAError.unexpectedResponse }
        lock.withLock { offsets.append(Int(offset)) }
        let ids = Array(Int(offset)..<min(Int(offset + limit), total))
        return .array(ids.map { ["item_id": .string("\($0)"), "provider": "library", "name": .string("Buch \($0)"), "uri": .string("library://audiobook/\($0)"), "media_type": "audiobook"] })
    }
}

@Suite("Ganzes Hörbuchregal")
struct AllAudiobooksTests {
    @Test func pagesArriveInOrder() async throws {
        let sender = ShelfSender(total: 1205)
        let books = try await MAClient(sender: sender).allAudiobooks(pageSize: 500)
        #expect(books.count == 1205)
        #expect(books.first?.itemId == "0")
        #expect(books.last?.itemId == "1204")
        #expect(sender.offsets.sorted() == [0, 500, 1000])
    }

    @Test func emptyShelfAsksNoPage() async throws {
        let sender = ShelfSender(total: 0)
        #expect(try await MAClient(sender: sender).allAudiobooks().isEmpty)
        #expect(sender.offsets.isEmpty)
    }
}
