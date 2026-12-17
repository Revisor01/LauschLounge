import Foundation
import Testing
@testable import LauschLoungeKit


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

    @Test func downloadsSurviveAFolderWithASpace() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lampion-\(UUID().uuidString)/Application Support/Downloads")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let index = DownloadIndex(records: [
            DownloadRecord(item: episode("kept", url: nil), podcast: nil, fileName: "kept.mp3", bytes: 3, added: Date(timeIntervalSince1970: 10))
        ])
        try Data(count: 3).write(to: folder.appending(path: "kept.mp3"))
        #expect(index.existing(in: folder).records.map(\.fileName) == ["kept.mp3"])
    }

    @Test func partsGetTheirOwnFileNames() {
        let book = episode("book", url: nil)
        let source = URL(string: "https://cdn.example/download")!
        let whole = DownloadRecord.fileName(for: book, source: source, format: "m4b")
        let first = DownloadRecord.fileName(for: book, source: source, format: "m4b", part: 0)
        let second = DownloadRecord.fileName(for: book, source: source, format: "m4b", part: 1)
        #expect(Set([whole, first, second]).count == 3)
        #expect(first.hasSuffix(".m4b"))
        #expect(first == DownloadRecord.fileName(for: book, source: source, format: "m4b", part: 0))
    }

    @Test func aBookInSeveralFilesNeedsEveryFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lampion-parts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let parts = [DownloadRecord.Part(fileName: "p0.m4b", start: 0), DownloadRecord.Part(fileName: "p1.m4b", start: 33658)]
        let book = DownloadRecord(item: episode("book", url: nil), podcast: nil, fileName: "p0.m4b", bytes: 9, added: Date(timeIntervalSince1970: 1), parts: parts)
        let index = DownloadIndex(records: [book])
        #expect(book.fileNames == ["p0.m4b", "p1.m4b"])
        try Data(count: 3).write(to: folder.appending(path: "p0.m4b"))
        #expect(index.existing(in: folder).records.isEmpty)
        try Data(count: 3).write(to: folder.appending(path: "p1.m4b"))
        #expect(index.existing(in: folder).records.map(\.fileName) == ["p0.m4b"])
        let file = folder.appending(path: "index.json")
        try index.save(to: file)
        #expect(DownloadIndex.load(from: file).records.first?.parts == parts)
    }

    @Test func recordsFromBeforePartsStillLoad() throws {
        let single = DownloadRecord(item: episode("old", url: nil), podcast: nil, fileName: "old.mp3", bytes: 1, added: Date(timeIntervalSince1970: 1))
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(single)) as! [String: Any]
        json["parts"] = nil
        let decoded = try JSONDecoder().decode(DownloadRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.parts == nil)
        #expect(decoded.fileNames == ["old.mp3"])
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


    // Am 04.12.2026 gegen 2.10.15 geprüft: fully_played false mit seconds_played 60 ergibt resume_position_ms 60000.

    @Test func aSizeRecordedAsZeroIsMeasuredAgain() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "lampion-zero-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = [DownloadRecord.Part(fileName: "a.m4b", start: 0), DownloadRecord.Part(fileName: "b.m4b", start: 60)]
        let book = DownloadRecord(item: episode("book", url: nil), podcast: nil, fileName: "a.m4b", bytes: 0, added: Date(timeIntervalSince1970: 1), parts: parts)
        let song = DownloadRecord(item: episode("song", url: nil), podcast: nil, fileName: "s.mp3", bytes: 0, added: Date(timeIntervalSince1970: 2))
        try Data(count: 500).write(to: folder.appending(path: "a.m4b"))
        try Data(count: 250).write(to: folder.appending(path: "b.m4b"))
        try Data(count: 40).write(to: folder.appending(path: "s.mp3"))
        let fixed = DownloadIndex(records: [book, song]).existing(in: folder)
        #expect(fixed.records.map(\.bytes) == [40, 750])
        #expect(fixed.totalBytes == 790)
    }

    @Test func clearingPendingDownloadsNamesTheFilesAlreadyInPlace() {
        let book = episode("book", url: nil)
        let source = URL(string: "https://cdn.example/book.mp3")!
        var first = PendingDownload(item: book, podcast: nil, source: source, format: "mp3", part: 0, start: 0, total: 3)
        first.done = "book-0.mp3"
        var second = PendingDownload(item: book, podcast: nil, source: source, format: "mp3", part: 1, start: 600, total: 3)
        second.done = "book-1.mp3"
        let third = PendingDownload(item: book, podcast: nil, source: source, format: "mp3", part: 2, start: 1200, total: 3)
        var pending = ["book#0": first, "book#1": second, "book#2": third, "other": PendingDownload(item: episode("other", url: nil), podcast: nil, source: source)]
        let files = PendingDownload.clear(&pending)
        #expect(files == ["book-0.mp3", "book-1.mp3"])
        #expect(pending.isEmpty)
    }

    @Test func pendingDownloadsKeepTheirStoredForm() throws {
        var entry = PendingDownload(item: episode("x", url: nil), podcast: nil, source: URL(string: "https://cdn.example/x.mp3")!, format: "mp3", part: 1, start: 12, total: 2, estimate: 900)
        entry.done = "x-1.mp3"
        entry.bytes = 700
        let stored = try JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any]
        #expect(Set(stored?.keys.map { $0 } ?? []) == ["item", "source", "format", "part", "start", "total", "done", "bytes", "estimate"])
        let copy = try JSONDecoder().decode(PendingDownload.self, from: JSONEncoder().encode(entry))
        #expect(copy.done == "x-1.mp3")
        #expect(copy.bytes == 700)
        #expect(copy.estimate == 900)
    }
}
