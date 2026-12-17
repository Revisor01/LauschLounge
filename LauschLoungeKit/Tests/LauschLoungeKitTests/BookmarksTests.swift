import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Lesezeichen")
struct BookmarksTests {
    @Test func keptInOrderAndOnePerSecond() {
        var marks = Bookmarks()
        marks.add(Bookmark(time: 300, note: "später"), to: "b")
        marks.add(Bookmark(time: 60, note: "früh"), to: "b")
        marks.add(Bookmark(time: 300, note: "neu"), to: "b")
        #expect(marks.of("b").map(\.time) == [60, 300])
        #expect(marks.of("b").last?.note == "neu")
        marks.remove(at: 60, from: "b")
        marks.remove(at: 300, from: "b")
        #expect(marks.items["b"] == nil)
    }

    @Test func negativeTimesStartAtZero() {
        #expect(Bookmark(time: -5, note: "").time == 0)
    }

    @Test func noteSuggestsTheChapterElseTheTime() {
        let chapters = [Chapter(position: 0, name: "Eins", start: 0, end: 100), Chapter(position: 1, name: "Zwei", start: 100, end: 200)]
        #expect(Bookmarks.suggestedNote(at: 150, chapters: chapters) == "Zwei")
        #expect(Bookmarks.suggestedNote(at: 3_725, chapters: []) == "1:02:05")
        #expect(Bookmarks.suggestedNote(at: 65, chapters: []) == "1:05")
    }

    @Test func readsTheServerBookmarksByBook() throws {
        let json = """
        {"username":"x","bookmarks":[
          {"libraryItemId":"li_1","title":"die Stelle","time":16.7,"createdAt":1668120083771},
          {"libraryItemId":"li_1","title":"vorher","time":4,"createdAt":1668120000000},
          {"libraryItemId":"li_2","title":"anders","time":99},
          {"title":"ohne Buch","time":1}
        ]}
        """
        let marks = try AudiobookshelfClient.bookmarks(from: Data(json.utf8))
        #expect(marks["li_1"]?.map(\.time) == [4, 16])
        #expect(marks["li_1"]?.last?.note == "die Stelle")
        #expect(marks["li_1"]?.last?.created == Date(timeIntervalSince1970: 1_668_120_083.771))
        #expect(marks["li_2"]?.count == 1)
        #expect(marks.count == 2)
    }

    @Test func requestsMatchTheServer() throws {
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "k")
        let create = client.bookmarkRequest(itemId: "li_1", bookmark: Bookmark(time: 16, note: "hier"), isNew: true)
        #expect(create.httpMethod == "POST")
        #expect(create.url?.absoluteString == "https://abs.example/api/me/item/li_1/bookmark")
        #expect(String(decoding: try #require(create.httpBody), as: UTF8.self) == #"{"time":16,"title":"hier"}"#)
        #expect(client.bookmarkRequest(itemId: "li_1", bookmark: Bookmark(time: 16, note: ""), isNew: false).httpMethod == "PATCH")
        let remove = client.removeBookmarkRequest(itemId: "li_1", time: 16)
        #expect(remove.httpMethod == "DELETE")
        #expect(remove.url?.absoluteString == "https://abs.example/api/me/item/li_1/bookmark/16")
    }

    @Test func sharedBookmarksMergeAndRemovalsWin() {
        let uri = "feed://https%3A%2F%2Fx/e|1"
        let key = CloudState.bookmarkKey(uri, time: 42)
        #expect(CloudState.bookmarkParts(key)?.uri == uri)
        #expect(CloudState.bookmarkParts(key)?.time == 42)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var here = CloudState()
        here.bookmarks[key] = Stamped(Bookmark(time: 42, note: "a"), updated: start)
        var there = CloudState()
        there.bookmarks[key] = Stamped(nil, updated: start.addingTimeInterval(5))
        there.bookmarks[CloudState.bookmarkKey("e2", time: 7)] = Stamped(Bookmark(time: 7, note: "b"), updated: start)
        let changed = here.merge(there)
        #expect(changed)
        #expect(here.bookmarkLists[uri] == nil)
        #expect(here.bookmarkLists["e2"]?.first?.note == "b")
        here.trim(now: start.addingTimeInterval(100 * 86_400))
        #expect(here.bookmarks[key] == nil)
        #expect(here.bookmarks.count == 1)
    }
}
