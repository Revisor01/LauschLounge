import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A podcast as its RSS feed describes it.
public struct PodcastFeed: Sendable, Equatable {
    public var title: String
    public var author: String
    public var summary: String
    public var image: URL?
    public var link: URL?
    public var episodes: [FeedEpisode]

    public init(title: String = "", author: String = "", summary: String = "", image: URL? = nil, link: URL? = nil, episodes: [FeedEpisode] = []) {
        self.title = title
        self.author = author
        self.summary = summary
        self.image = image
        self.link = link
        self.episodes = episodes
    }
}

/// One episode of a feed; only items with an audio file count.
public struct FeedEpisode: Codable, Sendable, Hashable, Identifiable {
    /// The feed's guid, else the audio address, so it stays the same across refreshes.
    public var id: String
    public var title: String
    public var summary: String
    public var published: Date?
    public var audio: URL
    public var mimeType: String?
    public var bytes: Int64?
    /// In seconds.
    public var duration: Double?
    public var image: URL?
    public var link: URL?
    public var chapters: [Chapter]
    /// Chapters as a separate JSON file, for feeds that do not list them inline.
    public var chaptersURL: URL?
    public var season: Int?
    public var number: Int?
    /// The show notes with their markup, which may keep a part for each chapter.
    public var notes: String?
    /// The best transcript the feed offers, with its media type.
    public var transcript: TranscriptLink?

    public init(
        id: String, title: String, summary: String = "", published: Date? = nil, audio: URL, mimeType: String? = nil,
        bytes: Int64? = nil, duration: Double? = nil, image: URL? = nil, link: URL? = nil, chapters: [Chapter] = [],
        chaptersURL: URL? = nil, season: Int? = nil, number: Int? = nil, notes: String? = nil, transcript: TranscriptLink? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.published = published
        self.audio = audio
        self.mimeType = mimeType
        self.bytes = bytes
        self.duration = duration
        self.image = image
        self.link = link
        self.chapters = chapters
        self.chaptersURL = chaptersURL
        self.season = season
        self.number = number
        self.notes = notes
        self.transcript = transcript
    }
}

public enum FeedError: Error, Equatable, LocalizedError {
    case notAFeed
    case malformed(String)

    public var errorDescription: String? {
        switch self {
        case .notAFeed: String(localized: "This address is not a podcast feed.", bundle: .module)
        case .malformed(let details): String(localized: "The feed could not be read: \(details)", bundle: .module)
        }
    }
}

extension PodcastFeed {
    /// Reads an RSS 2.0 feed with the iTunes, Podcasting 2.0 and Podlove extensions.
    public static func parse(_ data: Data) throws -> PodcastFeed {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = reader
        let ok = parser.parse()
        guard reader.sawChannel else {
            if !ok, let error = parser.parserError { throw FeedError.malformed(error.localizedDescription) }
            throw FeedError.notAFeed
        }
        // A broken tail keeps the episodes read up to it, as podcast apps do.
        return reader.feed
    }
}

private enum Namespace {
    static let itunes = "http://www.itunes.com/dtds/podcast-1.0.dtd"
    static let podcast = "https://podcastindex.org/namespace/1.0"
    static let content = "http://purl.org/rss/1.0/modules/content/"
    static let simpleChapters = "http://podlove.org/simple-chapters"
}

private final class FeedReader: NSObject, XMLParserDelegate {
    var feed = PodcastFeed()
    var sawChannel = false

    private var text = ""
    private var depth = 0
    private var itemDepth: Int?
    private var item = ItemDraft()
    private var channelItunesTitle = ""
    private var channelItunesSummary = ""
    private var channelImageURL: URL?

    private struct ItemDraft {
        var guid = ""
        var title = ""
        var itunesTitle = ""
        var description = ""
        var itunesSummary = ""
        var content = ""
        var published: Date?
        var audio: URL?
        var mimeType: String?
        var bytes: Int64?
        var duration: Double?
        var image: URL?
        var link: URL?
        var chapters: [(start: Double, title: String)] = []
        var chaptersURL: URL?
        var transcript: TranscriptLink?
        var season: Int?
        var number: Int?
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        depth += 1
        text = ""
        let ns = namespaceURI ?? ""
        if name == "channel", ns.isEmpty { sawChannel = true }
        if name == "item", ns.isEmpty, itemDepth == nil {
            itemDepth = depth
            item = ItemDraft()
            return
        }
        if itemDepth != nil {
            switch (ns, name) {
            case ("", "enclosure"):
                // Some feeds list a video next to the audio; the first audio file wins.
                let type = attributes["type"]
                if item.audio == nil || (item.mimeType?.hasPrefix("audio") != true && type?.hasPrefix("audio") == true),
                   let url = attributes["url"].flatMap(Self.url) {
                    item.audio = url
                    item.mimeType = type
                    item.bytes = attributes["length"].flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0 > 0 ? $0 : nil }
                }
            case (Namespace.itunes, "image"):
                item.image = attributes["href"].flatMap(Self.url) ?? item.image
            case (Namespace.podcast, "chapters"):
                item.chaptersURL = attributes["url"].flatMap(Self.url)
            case (Namespace.podcast, "transcript"):
                if let url = attributes["url"].flatMap(Self.url) {
                    let offered = TranscriptLink(url: url, type: attributes["type"] ?? "")
                    if offered.rank > (item.transcript?.rank ?? -1) { item.transcript = offered }
                }
            case (Namespace.simpleChapters, "chapter"):
                if let start = attributes["start"].flatMap(FeedValues.seconds) {
                    item.chapters.append((start, attributes["title"] ?? ""))
                }
            default: break
            }
        } else {
            switch (ns, name) {
            case (Namespace.itunes, "image"):
                channelImageURL = attributes["href"].flatMap(Self.url) ?? channelImageURL
            default: break
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { depth -= 1; text = "" }
        let ns = namespaceURI ?? ""
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = itemDepth {
            if depth == start, name == "item", ns.isEmpty {
                finishItem()
                itemDepth = nil
                return
            }
            // Only direct children, so a nested title (image, source) does not overwrite the episode's.
            guard depth == start + 1 else { return }
            switch (ns, name) {
            case ("", "title"): item.title = value
            case (Namespace.itunes, "title"): item.itunesTitle = value
            case ("", "guid"): item.guid = value
            case ("", "description"): item.description = value
            case (Namespace.itunes, "summary"): item.itunesSummary = value
            case (Namespace.content, "encoded"): item.content = value
            case ("", "pubDate"): item.published = FeedValues.date(value)
            case ("", "link"): item.link = Self.url(value)
            case (Namespace.itunes, "duration"): item.duration = FeedValues.seconds(value)
            case (Namespace.itunes, "season"): item.season = Int(value)
            case (Namespace.itunes, "episode"): item.number = Int(value)
            default: break
            }
            return
        }
        // Channel children sit at depth 3: rss > channel > element.
        guard depth == 3 else {
            if depth == 4, ns.isEmpty, name == "url", channelImageURL == nil { channelImageURL = Self.url(value) }
            return
        }
        switch (ns, name) {
        case ("", "title"): feed.title = value
        case (Namespace.itunes, "title"): channelItunesTitle = value
        case (Namespace.itunes, "author"): feed.author = value
        case ("", "description"): feed.summary = value
        case (Namespace.itunes, "summary"): channelItunesSummary = value
        case ("", "link"): feed.link = Self.url(value)
        default: break
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) { finishChannel() }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { finishChannel() }

    private var channelFinished = false

    private func finishChannel() {
        guard !channelFinished else { return }
        channelFinished = true
        if feed.title.isEmpty { feed.title = channelItunesTitle }
        if feed.summary.isEmpty { feed.summary = channelItunesSummary }
        feed.summary = feed.summary.plainText
        feed.image = channelImageURL
    }

    private func finishItem() {
        guard let audio = item.audio else { return }
        let title = item.title.isEmpty ? item.itunesTitle : item.title
        let summary = [item.description, item.itunesSummary, item.content].first { !$0.isEmpty } ?? ""
        let content = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = content.isEmpty || content == item.description.trimmingCharacters(in: .whitespacesAndNewlines) ? nil : content
        let starts = item.chapters.sorted { $0.start < $1.start }
        let chapters = starts.enumerated().map { index, chapter in
            Chapter(position: index + 1, name: chapter.title, start: chapter.start,
                    end: index + 1 < starts.count ? starts[index + 1].start : item.duration)
        }
        feed.episodes.append(FeedEpisode(
            id: item.guid.isEmpty ? audio.absoluteString : item.guid,
            title: title.plainText,
            summary: summary.plainText,
            published: item.published,
            audio: audio,
            mimeType: item.mimeType,
            bytes: item.bytes,
            duration: item.duration,
            image: item.image,
            link: item.link,
            chapters: chapters,
            chaptersURL: item.chaptersURL,
            season: item.season,
            number: item.number,
            notes: notes,
            transcript: item.transcript
        ))
    }

    static func url(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) ?? URL(string: trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? ""),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }
}

/// Values as feeds really write them.
enum FeedValues {
    /// Seconds from "409", "409.5", "05:40" or "1:02:03.250".
    static func seconds(_ string: String) -> Double? {
        let parts = string.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }

    private static let dateFormats = [
        "EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz",
        "EEE, d MMM yyyy HH:mm Z", "EEE, d MMM yyyy HH:mm zzz", "EEE, d MMM yyyy", "yyyy-MM-dd'T'HH:mm:ssZ",
    ]

    private static let formatters: [DateFormatter] = dateFormats.map { format in
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = format
        return formatter
    }

    private static let lock = NSLock()

    /// RFC 822 as feeds really write it: with or without weekday, numeric or named zone.
    static func date(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        for formatter in formatters {
            if let date = formatter.date(from: trimmed) { return date }
        }
        return nil
    }
}

extension String {
    /// Show notes without markup: tags dropped, paragraphs kept as line breaks, entities decoded.
    var plainText: String {
        guard contains("<") || contains("&") else { return trimmingCharacters(in: .whitespacesAndNewlines) }
        var result = self
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</li>", "</h1>", "</h2>", "</h3>", "</div>"] {
            result = result.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        result = result.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        result = result.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        result = result.decodingHTMLEntities
        result = result.replacingOccurrences(of: "[ \\t\\u00A0]+", with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: " *\\n *", with: "\n", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß",
        "ndash": "–", "mdash": "—", "hellip": "…", "bdquo": "„", "ldquo": "“", "rdquo": "”",
        "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "laquo": "«", "raquo": "»", "euro": "€",
        "eacute": "é", "egrave": "è", "aacute": "á", "agrave": "à", "copy": "©", "middot": "·",
    ]

    var decodingHTMLEntities: String {
        guard contains("&") else { return self }
        var result = ""
        var rest = self[...]
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(10).firstIndex(of: ";") {
                let name = after[..<semi]
                var decoded: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    decoded = UInt32(name.dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else if name.hasPrefix("#") {
                    decoded = UInt32(name.dropFirst()).flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else {
                    decoded = Self.namedEntities[String(name)]
                }
                if let decoded {
                    result += decoded
                    rest = after[after.index(after: semi)...]
                    continue
                }
            }
            result += "&"
            rest = after
        }
        result += rest
        return result
    }
}
