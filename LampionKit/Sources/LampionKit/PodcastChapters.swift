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

    /// The listed chapters keep their titles and gain the audio's pictures and links; with nothing to gain, the longer list wins.
    public static func merged(listed: [Chapter], embedded: [Chapter]) -> [Chapter] {
        guard !embedded.isEmpty else { return listed }
        guard !listed.isEmpty else { return embedded }
        var gained = false
        let joined = listed.map { chapter -> Chapter in
            guard let match = embedded.min(by: { abs($0.start - chapter.start) < abs($1.start - chapter.start) }),
                  abs(match.start - chapter.start) <= tolerance else { return chapter }
            var chapter = chapter
            if chapter.image == nil, let image = match.image { chapter.image = image; gained = true }
            if chapter.url == nil, let url = match.url { chapter.url = url; gained = true }
            return chapter
        }
        return !gained && embedded.count > listed.count ? embedded : joined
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
