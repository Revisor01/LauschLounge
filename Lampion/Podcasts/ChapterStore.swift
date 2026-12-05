import AVFoundation
import CryptoKit
import Foundation
import Observation
import LampionKit

/// Chapters of episodes beyond those the feed lists: the feed's chapters file first, else those inside the audio file, with their pictures.
@MainActor
@Observable
final class ChapterStore {
    private(set) var chapters: [String: [Chapter]] = [:]
    @ObservationIgnored private var tried: Set<String> = []

    /// Pictures from inside audio files, written out so covers can load them like any other.
    private let pictures = URL.cachesDirectory.appending(path: "ChapterPictures")

    func chapters(of item: MediaItem) -> [Chapter] {
        chapters[item.uri] ?? item.details.chapters
    }

    /// Looks once per item and session; the audio is the downloaded file where there is one.
    func load(_ item: MediaItem, audio: URL?) async {
        guard item.mediaType == .podcastEpisode, tried.insert(item.uri).inserted else { return }
        if let url = item.chaptersURL, let found = try? await fromFile(url), !found.isEmpty {
            chapters[item.uri] = found
            return
        }
        guard let audio else { return }
        var embedded = await Self.id3(in: audio, pictures: pictures)
        if embedded.isEmpty { embedded = await Self.embedded(in: audio, pictures: pictures) }
        // Embedded chapters win only when they add something: more of them, or pictures.
        let listed = item.details.chapters
        if !embedded.isEmpty, embedded.count >= listed.count || embedded.contains(where: { $0.image != nil }) {
            chapters[item.uri] = embedded
        }
    }

    private func fromFile(_ url: URL) async throws -> [Chapter] {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/json+chapters, application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard ((response as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2 else { return [] }
        return try PodcastChapters.parse(data)
    }

    /// Only the ID3 tag at the start of the file; a server that ignores the range is cut off once the tag is read.
    private nonisolated static func id3(in audio: URL, pictures: URL) async -> [Chapter] {
        let limit = 8 << 20
        var tag = Data()
        if audio.isFileURL {
            guard let handle = try? FileHandle(forReadingFrom: audio) else { return [] }
            defer { try? handle.close() }
            guard let header = try? handle.read(upToCount: 10), let length = ID3Chapters.tagLength(header: header), length <= limit else { return [] }
            tag = header + ((try? handle.read(upToCount: length - 10)) ?? Data())
        } else {
            var request = URLRequest(url: audio, timeoutInterval: 20)
            request.setValue("bytes=0-\(limit - 1)", forHTTPHeaderField: "Range")
            guard let (bytes, _) = try? await URLSession.shared.bytes(for: request) else { return [] }
            var length: Int?
            do {
                for try await byte in bytes {
                    tag.append(byte)
                    if tag.count == 10 {
                        guard let found = ID3Chapters.tagLength(header: tag), found <= limit else { return [] }
                        length = found
                    }
                    if let length, tag.count >= length { break }
                }
            } catch {
                return []
            }
        }
        try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true)
        return ID3Chapters.parse(tag).enumerated().map { index, found in
            Chapter(
                position: index + 1, name: found.title, start: found.start, end: found.end,
                image: found.picture.map { store($0, in: pictures) }, url: found.url
            )
        }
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
