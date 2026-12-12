import AVFoundation
import CryptoKit
import Foundation
import Observation
import LampionKit

/// Chapters of episodes beyond those the feed lists: the feed's chapters file, joined with the pictures inside the audio file.
@MainActor
@Observable
final class ChapterStore {
    private(set) var chapters: [String: [Chapter]] = [:]
    /// How inserted ads move an episode against its listed times, which transcripts share.
    private(set) var shifts: [String: [TimeShift]] = [:]
    @ObservationIgnored private var reads = ChapterReads()

    /// Pictures from inside audio files, written out so covers can load them like any other.
    private let pictures = URL.cachesDirectory.appending(path: "ChapterPictures")

    func chapters(of item: MediaItem) -> [Chapter] {
        chapters[item.uri] ?? item.details.chapters
    }

    /// Looks once per file of an item and session, again after the audio could not be read; the latest file asked for wins.
    func load(_ item: MediaItem, audio: URL?) async {
        guard item.mediaType == .podcastEpisode, reads.begin(item.uri, audio: audio) else { return }
        var found = item.details.chapters
        var source = "feed \(found.count)"
        if let url = item.chaptersURL, let listed = try? await fromFile(url), !listed.isEmpty {
            found = listed
            source = "chapters file \(listed.count)"
        }
        keep(found, of: item, audio: audio, final: false)
        // Many feeds list titles only and keep the pictures inside the audio.
        guard let audio, !found.contains(where: { $0.image != nil }) else {
            note(item, "\(source), \(audio == nil ? "no audio address" : "pictures listed")")
            return
        }
        let read = await Self.id3(in: audio, pictures: pictures)
        guard var embedded = read.chapters else {
            reads.failed(item.uri, audio: audio)
            note(item, "\(source), audio \(audio.isFileURL ? "file" : "stream") unreadable: \(read.detail)")
            return
        }
        if embedded.isEmpty { embedded = await Self.embedded(in: audio, pictures: pictures) }
        if reads.accepts(item.uri, audio: audio) { shifts[item.uri] = ChapterMerge.shifts(listed: found, embedded: embedded) }
        found = ChapterMerge.merged(listed: found, embedded: embedded)
        keep(found, of: item, audio: audio, final: true)
        note(item, "\(source), audio \(audio.isFileURL ? "file" : "stream") \(read.detail), \(embedded.count) inside with \(embedded.filter { $0.image != nil }.count) pictures, \(found.filter { $0.image != nil }.count) of \(found.count) shown with picture")
    }

    /// Before the audio is read, the feed's own chapters do not replace what another file of the episode gave.
    private func keep(_ found: [Chapter], of item: MediaItem, audio: URL?, final: Bool) {
        guard reads.accepts(item.uri, audio: audio) else { return }
        if found != item.details.chapters { chapters[item.uri] = found } else if final { chapters[item.uri] = nil }
    }

    private func note(_ item: MediaItem, _ detail: String) {
        PlaybackRecorder.shared.note(.app, "chapters of \(item.name.prefix(24)): \(detail)")
    }

    private func fromFile(_ url: URL) async throws -> [Chapter] {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json+chapters, application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard ((response as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2 else { return [] }
        return try PodcastChapters.parse(data)
    }

    /// Only the ID3 tag at the start of the file; no chapters when the audio could not be reached, so it is tried again later.
    private nonisolated static func id3(in audio: URL, pictures: URL) async -> (chapters: [Chapter]?, detail: String) {
        let limit = 8 << 20
        var tag = Data()
        if audio.isFileURL {
            guard let handle = try? FileHandle(forReadingFrom: audio) else { return ([], "cannot open") }
            defer { try? handle.close() }
            guard let header = try? handle.read(upToCount: 10) else { return ([], "empty") }
            guard let length = ID3Chapters.tagLength(header: header), length <= limit else { return ([], "no tag") }
            tag = header + ((try? handle.read(upToCount: length - 10)) ?? Data())
        } else {
            let remote = await remoteTag(audio, limit: limit)
            guard let data = remote.tag else { return (nil, remote.detail) }
            guard !data.isEmpty else { return ([], remote.detail) }
            tag = data
        }
        let detail = "tag \(tag.count) bytes"
        try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        let chapters = ID3Chapters.parse(tag).enumerated().map { index, found in
            Chapter(
                position: index + 1, name: found.title, start: found.start, end: found.end,
                image: found.picture.map { store($0, in: pictures) }, url: found.url
            )
        }
        return (chapters, detail)
    }

    /// The first ten bytes give the tag's length, the rest comes in one piece; byte by byte took seconds on a phone.
    private nonisolated static func remoteTag(_ audio: URL, limit: Int) async -> (tag: Data?, detail: String) {
        var request = URLRequest(url: audio, timeoutInterval: 20)
        request.setValue("bytes=0-\(limit - 1)", forHTTPHeaderField: "Range")
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch {
            return (nil, "request: \(error.localizedDescription)")
        }
        defer { bytes.task.cancel() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        var iterator = bytes.makeAsyncIterator()
        var head = Data()
        do {
            while head.count < 10, let byte = try await iterator.next() { head.append(byte) }
        } catch {
            return (nil, "HTTP \(status), head: \(error.localizedDescription)")
        }
        guard let length = ID3Chapters.tagLength(header: head), length <= limit else { return (Data(), "HTTP \(status), no tag") }
        if status == 206 {
            var rest = URLRequest(url: response.url ?? audio, timeoutInterval: 30)
            rest.setValue("bytes=10-\(length - 1)", forHTTPHeaderField: "Range")
            do {
                let (body, answer) = try await URLSession.shared.data(for: rest)
                let second = (answer as? HTTPURLResponse)?.statusCode ?? 0
                guard second == 206 else { return (nil, "rest HTTP \(second)") }
                return (head + body.prefix(length - 10), "HTTP 206")
            } catch {
                return (nil, "rest: \(error.localizedDescription)")
            }
        }
        // A server that ignores the range sends the whole file; it is cut off once the tag is read.
        var tag = head
        do {
            while tag.count < length, let byte = try await iterator.next() { tag.append(byte) }
        } catch {
            return (nil, "HTTP \(status), tag: \(error.localizedDescription)")
        }
        return (tag, "HTTP \(status)")
    }

    private nonisolated static func store(_ picture: Data, in folder: URL) -> String {
        let name = SHA256.hash(data: picture).prefix(12).map { String(format: "%02x", $0) }.joined() + ".img"
        let file = folder.appending(path: name)
        if !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { try? picture.write(to: file, options: .atomic) }
        return file.absoluteString
    }

    /// Chapters as MP4 files carry them, through AVFoundation.
    private nonisolated static func embedded(in audio: URL, pictures: URL) async -> [Chapter] {
        let asset = AVURLAsset(url: audio)
        guard let groups = try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages),
              !groups.isEmpty else { return [] }
        try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        var result: [Chapter] = []
        for (index, group) in groups.enumerated() {
            var title = ""
            if let item = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle).first {
                title = (try? await item.load(.stringValue)) ?? ""
            }
            var image: String?
            if let item = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierArtwork).first,
               let data = try? await item.load(.dataValue), !data.isEmpty {
                image = store(data, in: pictures)
            }
            let start = group.timeRange.start.seconds
            let end = group.timeRange.end.seconds
            result.append(Chapter(
                position: index + 1, name: title, start: start.isFinite ? start : 0,
                end: end.isFinite ? end : nil, image: image
            ))
        }
        return result
    }
}
