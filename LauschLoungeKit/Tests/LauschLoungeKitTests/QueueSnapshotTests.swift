import Foundation
import Testing
@testable import LauschLoungeKit

struct QueueSnapshotTests {
    private func track(_ id: String) -> MediaItem {
        MediaItem(itemId: id, provider: "plex", name: "Titel \(id)", uri: "plex://track/\(id)", mediaType: .track)
    }

    @Test func keepsQueuePlaceAndCollectionThroughDisk() throws {
        let album = MediaItem(itemId: "a", provider: "plex", name: "Album", uri: "plex://album/a", mediaType: .album)
        let snapshot = QueueSnapshot(items: [track("1"), track("2"), track("3")], collections: [album, album, nil], index: 1, position: 83.5)
        let back = try JSONDecoder().decode(QueueSnapshot.self, from: JSONEncoder().encode(snapshot))
        let restored = try #require(back.restorable)
        #expect(restored.items.map(\.uri) == ["plex://track/1", "plex://track/2", "plex://track/3"])
        #expect(restored.collections.map { $0?.uri } == ["plex://album/a", "plex://album/a", nil])
        #expect(restored.index == 1)
        #expect(restored.position == 83.5)
    }

    // Eine kaputte oder leere Sicherung darf den Player nicht in einen unmöglichen Zustand bringen.
    @Test func brokenSnapshotsAreDropped() {
        #expect(QueueSnapshot(items: [], collections: [], index: 0, position: 0).restorable == nil)
        #expect(QueueSnapshot(items: [track("1")], collections: [nil], index: 3, position: 0).restorable == nil)
        #expect(QueueSnapshot(items: [track("1")], collections: [nil], index: -1, position: 0).restorable == nil)
    }

    @Test func missingCollectionsAndOddPositionsAreMended() throws {
        let snapshot = QueueSnapshot(items: [track("1"), track("2")], collections: [], index: 0, position: -.infinity)
        let restored = try #require(snapshot.restorable)
        #expect(restored.collections.count == 2)
        #expect(restored.collections.allSatisfy { $0 == nil })
        #expect(restored.position == 0)
    }

    // Ein Sender läuft live; eine alte Stelle darin gibt es nicht.
    @Test func liveRadioStartsFresh() throws {
        let station = MediaItem(itemId: "s", provider: "radio", name: "Sender", uri: "radio://s", mediaType: .radio)
        let restored = try #require(QueueSnapshot(items: [station], collections: [nil], index: 0, position: 1200).restorable)
        #expect(restored.position == 0)
    }

    // Die Reihe wird selten gesichert, der Hörstand laufend: nach einem Kaltstart gilt der Hörstand.
    @Test func aBookOrEpisodeGoesOnAtItsListeningStateNotAtTheKeptPlace() {
        let book = MediaItem(itemId: "b", provider: "abs", name: "Buch", uri: "abs://audiobook/b", mediaType: .audiobook)
        let episode = MediaItem(itemId: "e", provider: "feed", name: "Folge", uri: "feed://episode/e", mediaType: .podcastEpisode)
        #expect(QueueSnapshot.position(of: book, kept: 100, known: { _ in 2_000 }) == 2_000)
        #expect(QueueSnapshot.position(of: episode, kept: 100, known: { _ in 0 }) == 0)
    }

    @Test func withoutAListeningStateTheKeptPlaceStands() {
        let book = MediaItem(itemId: "b", provider: "abs", name: "Buch", uri: "abs://audiobook/b", mediaType: .audiobook)
        #expect(QueueSnapshot.position(of: book, kept: 100, known: { _ in nil }) == 100)
        #expect(QueueSnapshot.position(of: book, kept: 100, known: { _ in -.infinity }) == 100)
    }

    // Musik hat keinen Hörstand; dort bleibt die gesicherte Stelle.
    @Test func musicKeepsTheKeptPlace() {
        #expect(QueueSnapshot.position(of: track("1"), kept: 83.5, known: { _ in 10 }) == 83.5)
    }
}
