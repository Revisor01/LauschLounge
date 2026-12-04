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
