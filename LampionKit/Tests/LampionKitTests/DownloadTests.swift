import Foundation
import Testing
@testable import LampionKit

/// Fails every command after the first `succeeding` ones.
private final class FlakySender: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private var left: Int
    private(set) var calls: [[String: JSONValue]] = []

    init(succeeding: Int) { left = succeeding }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        try lock.withLock {
            calls.append(args)
            guard left > 0 else { throw MAError.notConnected }
            left -= 1
            return .null
        }
    }
}

@Suite("Downloads")
struct DownloadTests {
    private func episodes() throws -> [MediaItem] {
        try JSONDecoder().decode([MediaItem].self, from: fixture("podcast_episodes_page"))
    }

    private func episode(_ id: String, url: String?) -> MediaItem {
        MediaItem(
            itemId: id, provider: "overcast--example", name: "Folge \(id)", uri: "overcast--example://podcast_episode/\(id)",
            mediaType: .podcastEpisode,
            providerMappings: [ProviderMapping(itemId: id, providerDomain: "overcast", providerInstance: "overcast--example", url: url)]
        )
    }

    // Folgen von music/podcasts/podcast_episodes am 04.12.2026 gegen 2.10.15 mitgeschnitten.
    @Test func downloadAddressComesFromTheProvider() throws {
        let real = try episodes()
        #expect(real[0].downloadURL?.absoluteString == "https://ndr-podcast.ard-mcdn.de/progressive/2026/1201/AU-20261201-1504-3600.mp3")
        #expect(episode("a", url: nil).downloadURL == nil)
        #expect(episode("b", url: "spotify:episode:123").downloadURL == nil)
        #expect(episode("c", url: "").downloadURL == nil)
    }

    // Antworten von music/search am 04.12.2026: Spotify trägt dort die Webseite ein, keine Audiodatei.
    @Test func pagesAreNoDownloads() {
        let spotify = MediaItem(
            itemId: "1", provider: "spotify--example", name: "Folge", uri: "spotify--example://podcast_episode/1", mediaType: .podcastEpisode,
            providerMappings: [ProviderMapping(itemId: "1", providerDomain: "spotify", providerInstance: "spotify--example", url: "https://open.spotify.com/episode/1")]
        )
        #expect(spotify.downloadURL == nil)
        let track = MediaItem(
            itemId: "2", provider: "plex--example", name: "Titel", uri: "plex--example://track/2", mediaType: .track,
            providerMappings: [ProviderMapping(itemId: "2", providerDomain: "plex", providerInstance: "plex--example", url: "https://cdn.example/2.mp3")]
        )
        #expect(track.downloadURL == nil)
    }

    @Test func addressSurvivesTheDiskCache() throws {
        let real = try episodes()[0]
        let copy = try JSONDecoder().decode(MediaItem.self, from: JSONEncoder().encode(real))
        #expect(copy.downloadURL == real.downloadURL)
    }

    @Test func fileNameIsStableAndKeepsTheFormat() {
        let item = episode("x", url: nil)
        let mp3 = DownloadRecord.fileName(for: item, source: URL(string: "https://cdn.example/a/audio.mp3?utm=1")!)
        #expect(mp3.hasSuffix(".mp3"))
        #expect(mp3.count == 36)
        #expect(mp3 == DownloadRecord.fileName(for: item, source: URL(string: "https://other.example/b.mp3")!))
        #expect(DownloadRecord.fileName(for: item, source: URL(string: "https://cdn.example/a.M4A")!).hasSuffix(".m4a"))
        #expect(DownloadRecord.fileName(for: item, source: URL(string: "https://cdn.example/stream")!).hasSuffix(".mp3"))
        #expect(DownloadRecord.fileName(for: episode("y", url: nil), source: URL(string: "https://cdn.example/a.mp3")!) != mp3)
    }

    @Test func indexFindsTheLibraryCopyAndReplaces() {
        let provider = episode("7", url: "https://cdn.example/7.mp3")
        // The library's copy of the same episode, as the podcast lists show it.
        let library = MediaItem(
            itemId: "99", provider: "library", name: "Folge 7", uri: "library://podcast_episode/99", mediaType: .podcastEpisode,
            providerMappings: [ProviderMapping(itemId: "7", providerDomain: "overcast", providerInstance: "overcast--example")]
        )
        var index = DownloadIndex()
        index.add(DownloadRecord(item: provider, podcast: nil, fileName: "a.mp3", bytes: 100, added: Date(timeIntervalSince1970: 1)))
        index.add(DownloadRecord(item: episode("8", url: nil), podcast: nil, fileName: "b.mp3", bytes: 50, added: Date(timeIntervalSince1970: 2)))
        #expect(index.record(for: library)?.fileName == "a.mp3")
        index.add(DownloadRecord(item: library, podcast: nil, fileName: "c.mp3", bytes: 120, added: Date(timeIntervalSince1970: 3)))
        #expect(index.records.map(\.fileName) == ["c.mp3", "b.mp3"])
        #expect(index.totalBytes == 170)
        #expect(index.remove(provider)?.fileName == "c.mp3")
        #expect(index.records.map(\.fileName) == ["b.mp3"])
        #expect(index.remove(provider) == nil)
    }

    @Test func indexRoundTripAndMissingFiles() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lampion-downloads-\(UUID().uuidString)")
        let file = folder.appending(path: "index.json")
        #expect(DownloadIndex.load(from: file) == DownloadIndex())
        let index = DownloadIndex(records: [
            DownloadRecord(item: try episodes()[0], podcast: nil, fileName: "kept.mp3", bytes: 3, added: Date(timeIntervalSince1970: 10)),
            DownloadRecord(item: episode("gone", url: nil), podcast: nil, fileName: "gone.mp3", bytes: 4, added: Date(timeIntervalSince1970: 5))
        ])
        try index.save(to: file)
        #expect(DownloadIndex.load(from: file) == index)
        try Data(count: 3).write(to: folder.appending(path: "kept.mp3"))
        #expect(index.existing(in: folder).records.map(\.fileName) == ["kept.mp3"])
    }

    @Test func outboxKeepsTheLatestPerItem() {
        let a = episode("a", url: nil), b = episode("b", url: nil)
        var outbox = ProgressOutbox()
        outbox.record(ProgressReport(item: a, seconds: 60, finished: false, at: Date(timeIntervalSince1970: 100)))
        outbox.record(ProgressReport(item: b, seconds: 5, finished: false, at: Date(timeIntervalSince1970: 50)))
        outbox.record(ProgressReport(item: a, seconds: 30, finished: false, at: Date(timeIntervalSince1970: 90)))
        #expect(outbox.pending.map(\.seconds) == [5, 60])
        let sent = outbox.pending[1]
        outbox.record(ProgressReport(item: a, seconds: 120, finished: true, at: Date(timeIntervalSince1970: 200)))
        // A report that was overtaken while it travelled stays until the newer one is sent.
        outbox.delivered(sent)
        #expect(outbox.pending.map(\.seconds) == [5, 120])
    }

    @Test func deliveryStopsAtTheFirstFailure() async {
        var outbox = ProgressOutbox()
        outbox.record(ProgressReport(item: episode("a", url: nil), seconds: 61, finished: false, at: Date(timeIntervalSince1970: 1)))
        outbox.record(ProgressReport(item: episode("b", url: nil), seconds: 0, finished: true, at: Date(timeIntervalSince1970: 2)))
        outbox.record(ProgressReport(item: episode("c", url: nil), seconds: 9, finished: false, at: Date(timeIntervalSince1970: 3)))
        let sender = FlakySender(succeeding: 1)
        let delivered = await MAClient(sender: sender).deliver(outbox)
        #expect(delivered.map(\.item.itemId) == ["a"])
        #expect(sender.calls.count == 2)
    }

    // Am 04.12.2026 gegen 2.10.15 geprüft: fully_played false mit seconds_played 60 ergibt resume_position_ms 60000.
    @Test func progressReportShape() async throws {
        let sender = RecordingSender()
        try await MAClient(sender: sender).reportProgress(episode("a", url: nil), seconds: 754, finished: false)
        #expect(sender.last?.command == "music/mark_played")
        #expect(sender.last?.args["fully_played"] == false)
        #expect(sender.last?.args["seconds_played"] == 754)
        #expect(sender.last?.args["media_item"]?["uri"] == "overcast--example://podcast_episode/a")
        let encoded = try #require(String(data: JSONEncoder().encode(sender.last?.args["seconds_played"]), encoding: .utf8))
        #expect(encoded == "754")
    }
}
