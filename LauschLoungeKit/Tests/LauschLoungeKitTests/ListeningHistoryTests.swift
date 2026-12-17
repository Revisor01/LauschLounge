import Foundation
import Testing
@testable import LauschLoungeKit

struct ListeningHistoryTests {
    private func item(_ uri: String) -> MediaItem { MediaItem(itemId: uri, provider: "abs", name: uri, uri: uri, mediaType: .audiobook) }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func finishedBooksCountWithinTheWindow() {
        var history = ListeningHistory()
        let long = MediaItem(itemId: "l", provider: "abs", name: "l", uri: "l", mediaType: .audiobook, duration: 3_600)
        let short = MediaItem(itemId: "s", provider: "abs", name: "s", uri: "s", mediaType: .audiobook, duration: 600)
        let episode = MediaItem(itemId: "e", provider: "feed", name: "e", uri: "e", mediaType: .podcastEpisode, duration: 900)
        history.started(long, at: start)
        history.finished(long, at: start.addingTimeInterval(100))
        history.started(short, at: start.addingTimeInterval(-40 * 86_400))
        history.finished(short, at: start.addingTimeInterval(-40 * 86_400 + 100))
        history.started(episode, at: start)
        history.finished(episode, at: start.addingTimeInterval(100))
        let week = history.finishedBooks(since: start.addingTimeInterval(-7 * 86_400))
        #expect(week.count == 1)
        #expect(week.seconds == 3_600)
        let year = history.finishedBooks(since: start.addingTimeInterval(-365 * 86_400))
        #expect(year.count == 2)
        #expect(year.seconds == 4_200)
    }

    @Test func aResumeIsNoNewPlay() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.started(item("a"), at: start.addingTimeInterval(10 * 60))
        #expect(history.entry(for: "a")?.plays == 1)
        history.started(item("a"), at: start.addingTimeInterval(3 * 60 * 60))
        #expect(history.entry(for: "a")?.plays == 2)
        #expect(history.entry(for: "a")?.firstPlayed == start)
    }

    @Test func finishesAreCountedOncePerListening() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.finished(item("a"), at: start.addingTimeInterval(60))
        history.finished(item("a"), at: start.addingTimeInterval(61))
        #expect(history.entry(for: "a")?.finishes == 1)
        history.started(item("a"), at: start.addingTimeInterval(120))
        #expect(history.entry(for: "a")?.plays == 2)
        history.finished(item("a"), at: start.addingTimeInterval(180))
        #expect(history.entry(for: "a")?.finishes == 2)
        #expect(history.entry(for: "a")?.lastFinished == start.addingTimeInterval(180))
    }

    @Test func newestFirstAndGroupedByDay() {
        var history = ListeningHistory()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        history.started(item("a"), at: start)
        history.started(item("b"), at: start.addingTimeInterval(60))
        history.started(item("c"), at: start.addingTimeInterval(2 * 86400))
        #expect(history.entries.map(\.item.uri) == ["c", "b", "a"])
        let days = history.byDay(calendar: calendar)
        #expect(days.map { $0.entries.map(\.item.uri) } == [["c"], ["b", "a"]])
        history.remove("b")
        #expect(history.entries.map(\.item.uri) == ["c", "a"])
    }

    @Test func aFinishWithoutStartStillCounts() {
        var history = ListeningHistory()
        history.finished(item("x"), at: start)
        #expect(history.entry(for: "x")?.plays == 1)
        #expect(history.entry(for: "x")?.finishes == 1)
    }

    @Test func downloadsBySort() {
        func record(_ uri: String, _ type: MediaType, _ bytes: Int64) -> DownloadRecord {
            DownloadRecord(item: MediaItem(itemId: uri, provider: "x", name: uri, uri: uri, mediaType: type), podcast: nil, fileName: uri, bytes: bytes, added: start)
        }
        let index = DownloadIndex(records: [record("t", .track, 5), record("e1", .podcastEpisode, 7), record("e2", .podcastEpisode, 3), record("b", .audiobook, 100)])
        #expect(index.bytes(of: .podcastEpisode) == 10)
        #expect(index.records(of: .podcastEpisode).count == 2)
        #expect(index.bytes(of: .track) == 5)
        #expect(index.bytes(of: .audiobook) == 100)
    }

    // Einträge aus der Zeit vor der Zählung zeigen wenigstens, was zu Ende und was angefangen gehört wurde.
    @Test func heardTimeFallsBackToFinishedListeningsAndProgress() {
        var history = ListeningHistory()
        let episode = MediaItem(itemId: "e", provider: "feed", name: "Folge", uri: "feed://e", mediaType: .podcastEpisode, duration: 3600)
        history.started(episode, at: Date(timeIntervalSince1970: 0))
        history.finished(episode, at: Date(timeIntervalSince1970: 10))
        history.started(episode, at: Date(timeIntervalSince1970: 15))
        history.finished(episode, at: Date(timeIntervalSince1970: 20))
        let entry = history.entries[0]
        #expect(entry.listened == nil)
        #expect(entry.heardSeconds() == 7200)
        #expect(entry.heardSeconds(inProgress: 600) == 7800)
    }

    @Test func countedTimeWinsWhenItIsMore() {
        var history = ListeningHistory()
        let episode = MediaItem(itemId: "e", provider: "feed", name: "Folge", uri: "feed://e", mediaType: .podcastEpisode, duration: 3600)
        history.started(episode, at: Date(timeIntervalSince1970: 0))
        history.addListened(5000, to: episode.uri)
        #expect(history.entries[0].heardSeconds(inProgress: 600) == 5000)
    }

    @Test func listenedTimeAddsUpPerItem() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.addListened(60, to: "a")
        history.addListened(90.5, to: "a")
        history.addListened(30, to: "unbekannt")
        history.addListened(-5, to: "a")
        #expect(history.entry(for: "a")?.listened == 150.5)
        #expect(history.entry(for: "unbekannt") == nil)
    }

    // Ein Verlauf aus der Zeit vor der Hördauer lässt sich weiter lesen.
    @Test func olderHistoryWithoutListenedTimeDecodes() throws {
        let old = #"{"entries":[{"item":{"item_id":"a","provider":"abs","name":"a","uri":"a","media_type":"audiobook"},"firstPlayed":0,"lastPlayed":0,"plays":1,"finishes":0}]}"#
        let history = try JSONDecoder().decode(ListeningHistory.self, from: Data(old.utf8))
        #expect(history.entry(for: "a")?.listened == nil)
        #expect(history.entry(for: "a")?.plays == 1)
    }

    @Test func listeningsFromElsewhereBringTheirTime() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.addListened(100, to: "a")
        let heard = [ListeningHistory.Heard(item: item("a"), started: start.addingTimeInterval(3600), ended: start.addingTimeInterval(3900)),
                     ListeningHistory.Heard(item: item("b"), started: start, ended: start.addingTimeInterval(120))]
        let merged = history.merging(heard)
        #expect(merged.entry(for: "a")?.listened == 400)
        #expect(merged.entry(for: "b")?.listened == 120)
    }

    // Ein Neustart der App mitten im Hören (etwa nach einem Update) startet den Titel erneut; die Zeile zeigt weiter den Beginn.
    @Test func aResumeKeepsWhenTheListeningBegan() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.started(item("a"), at: start.addingTimeInterval(22 * 60))
        #expect(history.entry(for: "a")?.began == start)
        #expect(history.entry(for: "a")?.lastPlayed == start.addingTimeInterval(22 * 60))
    }

    @Test func aNewListeningBeginsAnew() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.started(item("a"), at: start.addingTimeInterval(3 * 60 * 60))
        #expect(history.entry(for: "a")?.began == start.addingTimeInterval(3 * 60 * 60))
        history.finished(item("a"), at: start.addingTimeInterval(3 * 60 * 60 + 60))
        history.started(item("a"), at: start.addingTimeInterval(3 * 60 * 60 + 120))
        #expect(history.entry(for: "a")?.began == start.addingTimeInterval(3 * 60 * 60 + 120))
    }

    @Test func olderHistoryBeganWhenLastPlayed() throws {
        let old = #"{"entries":[{"item":{"item_id":"a","provider":"abs","name":"a","uri":"a","media_type":"audiobook"},"firstPlayed":0,"lastPlayed":100,"plays":1,"finishes":0}]}"#
        let history = try JSONDecoder().decode(ListeningHistory.self, from: Data(old.utf8))
        #expect(history.entry(for: "a")?.began == Date(timeIntervalSinceReferenceDate: 100))
    }

    @Test func theLaterListeningGivesTheBeginning() {
        var history = ListeningHistory()
        history.started(item("a"), at: start)
        history.started(item("b"), at: start)
        let heard = [ListeningHistory.Heard(item: item("a"), started: start.addingTimeInterval(2 * 3600), ended: start.addingTimeInterval(2 * 3600 + 600)),
                     ListeningHistory.Heard(item: item("a"), started: start.addingTimeInterval(2 * 3600 + 900), ended: start.addingTimeInterval(2 * 3600 + 1200)),
                     ListeningHistory.Heard(item: item("b"), started: start.addingTimeInterval(-3600), ended: start.addingTimeInterval(-3000)),
                     ListeningHistory.Heard(item: item("c"), started: start, ended: start.addingTimeInterval(60))]
        let merged = history.merging(heard)
        #expect(merged.entry(for: "a")?.began == start.addingTimeInterval(2 * 3600))
        #expect(merged.entry(for: "b")?.began == start)
        #expect(merged.entry(for: "c")?.began == start)
    }
}
