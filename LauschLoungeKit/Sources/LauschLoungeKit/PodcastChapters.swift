import Foundation

/// Chapters of an episode from the places podcasts keep them: a JSON file the feed points to, or the audio file itself.
public enum PodcastChapters {
    /// The JSON chapters file of the Podcasting 2.0 namespace; entries kept out of the table of contents still carry pictures, so all stay.
    public static func parse(_ data: Data) throws -> [Chapter] {
        struct Entry: Decodable {
            let startTime: Double?
            let endTime: Double?
            let title: String?
            let img: String?
            let url: String?
        }
        struct File: Decodable { let chapters: [Lossy<Entry>] }
        let entries = try JSONDecoder().decode(File.self, from: data).chapters.compactMap(\.value)
            .compactMap { entry in entry.startTime.map { (start: $0, entry: entry) } }
            .sorted { $0.start < $1.start }
        return entries.enumerated().map { index, pair in
            Chapter(
                position: index + 1, name: pair.entry.title ?? "", start: pair.start,
                end: pair.entry.endTime ?? (index + 1 < entries.count ? entries[index + 1].start : nil),
                image: pair.entry.img.flatMap(Self.web), url: pair.entry.url.flatMap(Self.web)
            )
        }
    }

    /// Only web addresses; anything else in a feed cannot be opened from the app.
    private static func web(_ raw: String) -> String? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespaces)), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url.absoluteString
    }
}

public extension MediaItem {
    /// The chapters file an episode's feed names.
    var chaptersURL: URL? {
        details.links.first { $0.type == ItemLink.chapters }.flatMap { URL(string: $0.url) }
    }
}

/// Joins chapters listed in the feed with those inside the audio file, which often alone carry the pictures.
public enum ChapterMerge {
    /// Chapter marks and chapters files round their times differently.
    static let tolerance = 1.0

    /// The listed chapters keep their titles and gain the audio's pictures, links and times; with nothing to gain, the longer list wins.
    public static func merged(listed: [Chapter], embedded: [Chapter]) -> [Chapter] {
        guard !embedded.isEmpty else { return listed }
        guard !listed.isEmpty else { return embedded }
        let find = matcher(embedded)
        var gained = false
        var offset = 0.0
        var shifted: [(chapter: Chapter, start: Double, end: Double?)] = []
        for chapter in listed {
            let match = find(chapter)
            var joined = chapter
            // Inserted ads move the chapters in the file; the audio's own times describe what plays.
            if let match {
                if abs(match.start - chapter.start) > tolerance { gained = true }
                offset = match.start - chapter.start
                if joined.image == nil, let image = match.image { joined.image = image; gained = true }
                if joined.url == nil, let url = match.url { joined.url = url; gained = true }
            }
            shifted.append((joined, chapter.start + offset, chapter.end.map { $0 + offset }))
        }
        guard gained || embedded.count <= listed.count || listed.contains(where: { $0.image != nil }) else { return embedded }
        let ordered = shifted.sorted { $0.start < $1.start }
        return ordered.enumerated().map { index, entry in
            let end = index + 1 < ordered.count ? ordered[index + 1].start : entry.end
            return Chapter(position: index + 1, name: entry.chapter.name, start: entry.start, end: end,
                           image: entry.chapter.image, url: entry.chapter.url)
        }
    }

    /// Where inserted ads move what the listed times describe; empty when the audio plays as listed.
    public static func shifts(listed: [Chapter], embedded: [Chapter]) -> [TimeShift] {
        let find = matcher(embedded)
        var result: [TimeShift] = []
        var offset = 0.0
        for chapter in listed.sorted(by: { $0.start < $1.start }) {
            guard let match = find(chapter) else { continue }
            let moved = match.start - chapter.start
            guard abs(moved - offset) > 0.05 else { continue }
            offset = moved
            result.append(TimeShift(from: chapter.start, by: moved))
        }
        return result
    }

    /// The chapter inside the audio that a listed one stands for: same title, else the nearest start.
    private static func matcher(_ embedded: [Chapter]) -> (Chapter) -> Chapter? {
        let titles = Dictionary(embedded.map { (SearchQuery.fold($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        return { chapter in
            titles[SearchQuery.fold(chapter.name)] ?? embedded
                .min(by: { abs($0.start - chapter.start) < abs($1.start - chapter.start) })
                .flatMap { abs($0.start - chapter.start) <= tolerance ? $0 : nil }
        }
    }
}

/// From `from` on in the listed times, the audio plays `by` seconds later.
public struct TimeShift: Equatable, Sendable {
    public let from: Double
    public let by: Double

    public init(from: Double, by: Double) {
        self.from = from
        self.by = by
    }
}

/// Which audio an episode's chapters were read from: servers that insert ads hand out other files over time, and only the one that plays counts.
public struct ChapterReads: Sendable {
    private var tried: Set<String> = []
    private var latest: [String: String] = [:]

    public init() {}

    /// True when this file of the episode has not been read yet; it is then the one whose result counts.
    public mutating func begin(_ uri: String, audio: URL?) -> Bool {
        let key = Self.key(uri, audio)
        guard tried.insert(key).inserted else { return false }
        latest[uri] = key
        return true
    }

    public func accepts(_ uri: String, audio: URL?) -> Bool {
        latest[uri] == Self.key(uri, audio)
    }

    public mutating func failed(_ uri: String, audio: URL?) {
        tried.remove(Self.key(uri, audio))
    }

    private static func key(_ uri: String, _ audio: URL?) -> String {
        uri + "\u{1F}" + (audio?.absoluteString ?? "")
    }
}

/// Show notes that keep a part for each chapter under a heading named like it.
public enum ChapterNotes {
    /// For each chapter the notes under its heading, up to the next heading; nil where there are none.
    public static func split(_ html: String, chapters: [Chapter]) -> [String?] {
        let headings = html.matches(of: /<h([1-6])[^>]*>(.*?)<\/h\1\s*>/.dotMatchesNewlines().ignoresCase())
        var sections: [String: String] = [:]
        for (offset, heading) in headings.enumerated() {
            let end = offset + 1 < headings.count ? headings[offset + 1].range.lowerBound : html.endIndex
            let body = String(html[heading.range.upperBound..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            let key = key(String(heading.output.2))
            guard !key.isEmpty, sections[key] == nil, hasText(body) else { continue }
            sections[key] = body
        }
        return chapters.map { chapter in
            let key = key(chapter.name)
            return key.isEmpty ? nil : sections[key]
        }
    }

    private static func key(_ html: String) -> String {
        let text = ShowNotes.decodeEntities(html.replacing(/<[^>]*>/, with: " "))
        return SearchQuery.fold(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    }

    /// Markup alone, such as an empty list, is no note.
    private static func hasText(_ html: String) -> Bool {
        !ShowNotes.decodeEntities(html.replacing(/<[^>]*>/, with: "")).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
