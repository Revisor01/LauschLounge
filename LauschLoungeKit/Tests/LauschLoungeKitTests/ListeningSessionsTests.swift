import Foundation
import Testing
@testable import LauschLoungeKit

struct ListeningSessionsTests {
    // Aufbau wie /api/me/listening-sessions am 04.12.2026 gegen Audiobookshelf gemessen; Titel ersetzt.
    let page = Data("""
    {"total":4,"numPages":2,"page":0,"itemsPerPage":3,"sessions":[
      {"id":"s1","libraryItemId":"b1","episodeId":null,"mediaType":"book","displayTitle":"Erstes Buch","displayAuthor":"Autorin A",
       "startedAt":1796365512220,"updatedAt":1796366535812,"timeListening":1021.1},
      {"id":"s2","libraryItemId":"p1","episodeId":"e1","mediaType":"podcast","displayTitle":"Folge","displayAuthor":"",
       "startedAt":1796365013699,"updatedAt":1796365026321},
      {"id":"s3","libraryItemId":"b2","mediaType":"book","displayTitle":"Zweites Buch",
       "startedAt":1796364871379,"updatedAt":1796365015126}
    ]}
    """.utf8)

    @Test func sessionsKeepBooksOnly() throws {
        let (sessions, pages) = try AudiobookshelfClient.sessions(from: page)
        #expect(pages == 2)
        #expect(sessions.map(\.id) == ["s1", "s3"])
        let first = try #require(sessions.first)
        #expect(first.startedAt == Date(timeIntervalSince1970: 1_796_365_512.220))
        #expect(first.heard.item.uri == "abs://audiobook/b1")
        #expect(first.heard.item.authors == ["Autorin A"])
        #expect(sessions[1].heard.item.authors.isEmpty)
        #expect(first.listened == 1021.1)
        #expect(sessions[1].listened == 0)
    }

    @Test func mostHeardAddsUpListeningPerBook() throws {
        func session(_ id: String, _ item: String, _ seconds: Double) -> AudiobookshelfClient.Session {
            AudiobookshelfClient.Session(id: id, libraryItemId: item, title: "", author: "", startedAt: .now, updatedAt: .now, listened: seconds)
        }
        let all = [session("1", "a", 400), session("2", "b", 3000), session("3", "a", 400), session("4", "c", 100)]
        #expect(all.mostHeard().map(\.itemId) == ["b", "a"])
        #expect(all.mostHeard().map(\.seconds) == [3000, 800])
    }

    @Test func sessionsRequestPages() {
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")
        #expect(client.listeningSessionsRequest(page: 1, perPage: 200).url?.absoluteString
                == "https://abs.example/api/me/listening-sessions?itemsPerPage=200&page=1")
    }

    private func heard(_ id: String, _ start: Double, _ end: Double) -> ListeningHistory.Heard {
        let item = MediaItem(itemId: id, provider: "abs", name: id, uri: "abs://audiobook/\(id)", mediaType: .audiobook)
        return ListeningHistory.Heard(item: item, started: Date(timeIntervalSince1970: start), ended: Date(timeIntervalSince1970: end))
    }

    @Test func sessionsCloseTogetherAreOneListening() {
        let merged = ListeningHistory().merging([
            heard("b1", 0, 600), heard("b1", 900, 1200), heard("b1", 10_000, 11_000), heard("b2", 50, 60)
        ])
        #expect(merged.entries.map(\.item.itemId) == ["b1", "b2"])
        let entry = try! #require(merged.entry(for: "abs://audiobook/b1"))
        #expect(entry.plays == 2)
        #expect(entry.firstPlayed == Date(timeIntervalSince1970: 0))
        #expect(entry.lastPlayed == Date(timeIntervalSince1970: 11_000))
        #expect(entry.finishes == 0)
    }

    @Test func mergingAddsToTheOwnHistoryAndLeavesItAlone() {
        var own = ListeningHistory()
        let book = heard("b1", 0, 0).item
        own.started(book, at: Date(timeIntervalSince1970: 20_000))
        own.finished(book, at: Date(timeIntervalSince1970: 25_000))
        let merged = own.merging([heard("b1", 0, 600)])
        let entry = try! #require(merged.entry(for: book.uri))
        #expect(entry.plays == 2)
        #expect(entry.finishes == 1)
        #expect(entry.firstPlayed == Date(timeIntervalSince1970: 0))
        #expect(entry.lastPlayed == Date(timeIntervalSince1970: 20_000))
        #expect(own.entry(for: book.uri)?.plays == 1)
    }

    @Test func forgottenSessionsStayOut() {
        let merged = ListeningHistory().merging([heard("b1", 0, 600), heard("b1", 5_000, 5_100), heard("b2", 0, 10)]) { uri in
            uri == "abs://audiobook/b1" ? Date(timeIntervalSince1970: 1_000) : nil
        }
        #expect(merged.entry(for: "abs://audiobook/b1")?.plays == 1)
        #expect(merged.entry(for: "abs://audiobook/b1")?.firstPlayed == Date(timeIntervalSince1970: 5_000))
        #expect(merged.entry(for: "abs://audiobook/b2")?.plays == 1)
    }
}
