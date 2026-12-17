import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("DownloadQueue")
struct DownloadQueueTests {
    private func track(_ id: String, album: String = "1") -> MediaItem {
        MediaItem(
            itemId: id, provider: "plex", name: "Titel \(id)", uri: "plex://track/\(id)", mediaType: .track,
            album: ItemReference(itemId: album, provider: "plex", name: "Album", uri: "plex://album/\(album)", mediaType: .album),
            providerMappings: []
        )
    }

    private let album = MediaItem(itemId: "1", provider: "plex", name: "Album", uri: "plex://album/1", mediaType: .album, providerMappings: [])

    @Test func runsAFewAtATimeInOrderAcrossAlbums() {
        var queue = DownloadQueue()
        for id in ["a", "b", "c"] { queue.add(track(id), collection: album) }
        for id in ["d", "e"] { queue.add(track(id, album: "2"), collection: nil) }
        queue.add(track("a"), collection: album)
        #expect(queue.startable().map(\.item.itemId) == ["a", "b", "c"])
        #expect(queue.startable().isEmpty)
        #expect(queue.settled("plex://track/b", .done) == nil)
        #expect(queue.startable().map(\.item.itemId) == ["d"])
        #expect(queue.running.map(\.item.itemId) == ["a", "c", "d"])
        #expect(queue.waiting.map(\.item.itemId) == ["e"])
    }

    @Test func aFailedDownloadGetsOneMoreTryAtTheBack() {
        var queue = DownloadQueue()
        for id in ["a", "b", "c", "d"] { queue.add(track(id), collection: album) }
        _ = queue.startable()
        #expect(queue.settled("plex://track/a", .failed)?.itemId == "a")
        #expect(queue.waiting.map(\.item.itemId) == ["d", "a"])
        #expect(queue.startable().map(\.item.itemId) == ["d"])
        #expect(queue.settled("plex://track/b", .done) == nil)
        #expect(queue.startable().map(\.item.itemId) == ["a"])
        #expect(queue.settled("plex://track/a", .failed) == nil)
        #expect(!queue.contains("plex://track/a"))
    }

    @Test func cancelledWaitingOrRunningLeavesTheQueue() {
        var queue = DownloadQueue()
        for id in ["a", "b", "c", "d"] { queue.add(track(id), collection: album) }
        _ = queue.startable()
        #expect(queue.settled("plex://track/d", .cancelled) == nil)
        #expect(queue.settled("plex://track/a", .cancelled) == nil)
        #expect(queue.waiting.isEmpty)
        #expect(queue.running.map(\.item.itemId) == ["b", "c"])
        #expect(queue.settled("plex://podcast_episode/x", .done) == nil)
        #expect(queue.running.count == 2)
    }

    @Test func survivesARestartWithTheRunningInFront() throws {
        var queue = DownloadQueue()
        for id in ["a", "b", "c", "d"] { queue.add(track(id), collection: album) }
        _ = queue.startable()
        var stored = DownloadQueue.load(from: try JSONEncoder().encode(queue))
        #expect(stored == queue)
        stored.restarted()
        #expect(stored.running.isEmpty)
        #expect(stored.waiting.map(\.item.itemId) == ["a", "b", "c", "d"])
        #expect(stored.waiting[0].collection?.uri == "plex://album/1")
        #expect(DownloadQueue.load(from: nil).isEmpty)
        #expect(DownloadQueue.load(from: Data("kaputt".utf8)).isEmpty)
    }

    @Test func coverageOfACollection() throws {
        #expect(CollectionCoverage(downloaded: 0, total: 16) == .none)
        #expect(CollectionCoverage(downloaded: 5, total: 16) == .partial)
        #expect(CollectionCoverage(downloaded: 16, total: 16) == .complete)
        // Ohne bekannte Titelzahl dürfen einige Titel nicht als ganzes Album gelten.
        #expect(CollectionCoverage(downloaded: 3, total: nil) == .partial)
        #expect(CollectionCoverage(downloaded: 0, total: nil) == .none)
        let playlist = MediaItem(itemId: "p", provider: "plex", name: "Liste", uri: "plex://playlist/p", mediaType: .playlist, providerMappings: [])
        let index = DownloadIndex(records: [
            DownloadRecord(item: track("a"), podcast: album, fileName: "a.mp3", bytes: 1, added: .now),
            DownloadRecord(item: track("b"), podcast: playlist, fileName: "b.mp3", bytes: 1, added: .now),
            DownloadRecord(item: track("c", album: "2"), podcast: playlist, fileName: "c.mp3", bytes: 1, added: .now)
        ])
        #expect(Set(index.records(in: album).map(\.item.itemId)) == ["a", "b"])
        #expect(Set(index.records(in: playlist).map(\.item.itemId)) == ["b", "c"])
    }
}
