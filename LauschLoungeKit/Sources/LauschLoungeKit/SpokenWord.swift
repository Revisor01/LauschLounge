import Foundation

// MARK: Chapters

public extension Array where Element == Chapter {
    /// Index of the chapter that plays at a position; before the first start it is the first chapter.
    func index(at position: Double) -> Int? {
        guard !isEmpty else { return nil }
        return lastIndex { $0.start <= position + 0.001 } ?? 0
    }

    /// The chapter that plays at a position.
    func current(at position: Double) -> Chapter? {
        index(at: position).map { self[$0] }
    }

    /// The name of the chapter that plays, nil where it has none.
    func title(at position: Double) -> String? {
        guard let name = current(at: position)?.name.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name
    }

    /// Where a chapter ends: its own end, else the next start, else the item's end.
    func end(of index: Int, duration: Double?) -> Double? {
        guard indices.contains(index) else { return nil }
        if let end = self[index].end, end > self[index].start { return end }
        if index + 1 < count { return self[index + 1].start }
        return duration
    }

    /// Where the chapter buttons lead: the next start, or back to the current start unless that was only just passed.
    func jump(from position: Double, forward: Bool) -> Double? {
        guard let current = index(at: position) else { return nil }
        if forward { return current + 1 < count ? self[current + 1].start : nil }
        if position - self[current].start > 3 || current == 0 { return self[current].start }
        return self[current - 1].start
    }

    /// Chapter starts as fractions of the duration, for ticks on a progress bar.
    func markers(duration: Double) -> [Double] {
        guard duration > 0 else { return [] }
        return map(\.start).filter { $0 > 0 && $0 < duration }.map { $0 / duration }
    }

    /// The position moved onto a chapter start when it lies within the tolerance, a share of the duration.
    func snapped(_ position: Double, duration: Double, tolerance: Double = 0.012) -> Double {
        guard duration > 0, let nearest = map(\.start).min(by: { abs($0 - position) < abs($1 - position) }) else { return position }
        return abs(nearest - position) <= tolerance * duration ? nearest : position
    }
}

// MARK: Sleep timer

/// When a sleep timer should stop playback.
public enum SleepTimerGoal: Hashable, Sendable {
    case minutes(Int)
    case endOfChapter
    /// The end of the chapter after the one playing.
    case endOfNextChapter
    /// The end of a chapter picked from the list, by its index.
    case endOfChapterAt(Int)
    case endOfItem

    /// The fixed durations on offer, in minutes.
    public static let minuteChoices = [5, 10, 15, 30, 45, 60]

    /// Seconds of wall-clock time until the goal, or nil when it cannot be reached from here.
    public func seconds(position: Double, duration: Double?, chapters: [Chapter], speed: Double = 1) -> Int? {
        let target: Double?
        switch self {
        case .minutes(let minutes):
            return minutes > 0 ? minutes * 60 : nil
        case .endOfChapter:
            target = chapters.index(at: position).flatMap { chapters.end(of: $0, duration: duration) }
        case .endOfNextChapter:
            target = chapters.index(at: position).flatMap { chapters.end(of: $0 + 1, duration: duration) }
        case .endOfChapterAt(let index):
            target = chapters.end(of: index, duration: duration)
        case .endOfItem:
            target = duration
        }
        guard let target, target > position else { return nil }
        return max(1, Int(((target - position) / max(speed, 0.1)).rounded(.up)))
    }
}

// MARK: Listening state

/// How far an audiobook or episode has been heard, as the server's play log stores it.
public struct PlayState: Codable, Hashable, Sendable {
    public var resumePositionMs: Int?
    public var fullyPlayed: Bool?

    public init(resumePositionMs: Int? = nil, fullyPlayed: Bool? = nil) {
        self.resumePositionMs = resumePositionMs
        self.fullyPlayed = fullyPlayed
    }
}

/// The three states a listener cares about.
public enum ListeningState: Hashable, Sendable {
    case unplayed
    case inProgress(Double)
    case finished

    public var isFinished: Bool { self == .finished }

    public var isInProgress: Bool {
        if case .inProgress = self { return true }
        return false
    }
}

/// A play log change, as the `playlog_updated` event carries it.
public struct PlaylogUpdate: Decodable, Sendable, Equatable {
    public let uri: String
    public let fullyPlayed: Bool
    public let secondsPlayed: Double

    enum CodingKeys: String, CodingKey {
        case uri, fullyPlayed = "fully_played", secondsPlayed = "seconds_played"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uri = try c.decode(String.self, forKey: .uri)
        fullyPlayed = (try? c.decodeIfPresent(Bool.self, forKey: .fullyPlayed)) ?? false
        secondsPlayed = (try? c.decodeIfPresent(Double.self, forKey: .secondsPlayed)) ?? 0
    }

    public var playState: PlayState {
        PlayState(resumePositionMs: Int(secondsPlayed * 1000), fullyPlayed: fullyPlayed)
    }
}

public extension MediaItem {
    /// The play state the server sent with the item.
    var playState: PlayState { PlayState(resumePositionMs: resumePositionMs, fullyPlayed: fullyPlayed) }

    /// Listening state from a play state; pass a newer one to override what the item carries.
    func listeningState(_ state: PlayState? = nil) -> ListeningState {
        let state = state ?? playState
        if state.fullyPlayed == true { return .finished }
        guard let resume = state.resumePositionMs, resume > 0 else { return .unplayed }
        guard let duration, duration > 0 else { return .inProgress(0) }
        return .inProgress(min(Double(resume) / 1000 / duration, 1))
    }

    /// Seconds left to hear, or nil without a duration or when finished.
    func remainingSeconds(_ state: PlayState? = nil) -> Double? {
        let state = state ?? playState
        guard let duration, duration > 0, state.fullyPlayed != true else { return nil }
        return max(0, duration - Double(state.resumePositionMs ?? 0) / 1000)
    }

    /// Whether two items are the same thing, also when one comes from the library and one from its provider.
    func isSame(as other: MediaItem) -> Bool {
        if uri == other.uri { return true }
        guard mediaType == other.mediaType else { return false }
        let mine = Set(providerMappings.map { "\($0.providerInstance)|\($0.itemId)" } + ["\(provider)|\(itemId)"])
        let theirs = other.providerMappings.map { "\($0.providerInstance)|\($0.itemId)" } + ["\(other.provider)|\(other.itemId)"]
        return theirs.contains { mine.contains($0) }
    }

    /// The release date as a date; servers send ISO 8601 with or without a time zone.
    var released: Date? { ReleaseDate.parse(details.releaseDate) }
}

// MARK: Shelf

/// Order of the audiobook shelf.
public enum ShelfSort: String, CaseIterable, Sendable {
    case recent, oldest, title, author, shortest, longest, progress
}

/// Which audiobooks or episodes a list shows.
public enum ShelfFilter: String, CaseIterable, Sendable {
    case all, inProgress, unplayed, finished

    func matches(_ state: ListeningState) -> Bool {
        switch self {
        case .all: true
        case .inProgress: state.isInProgress
        case .unplayed: state == .unplayed
        case .finished: state.isFinished
        }
    }
}

public enum ListeningShelf {
    /// Episodes or books begun and not finished, the last heard first; those never heard here follow by their order.
    public static func started(_ items: [MediaItem], states: [String: PlayState], lastHeard: [String: Date], limit: Int = 20) -> [MediaItem] {
        let begun = items.filter { $0.listeningState(states[$0.uri]).isInProgress }
        let ranked = begun.enumerated().sorted { lhs, rhs in
            let left = lastHeard[lhs.element.uri], right = lastHeard[rhs.element.uri]
            switch (left, right) {
            case let (l?, r?): return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.offset < rhs.offset
            }
        }
        return Array(ranked.prefix(limit).map(\.element))
    }

    /// Filters, searches and sorts items; `recent` keeps the given order, which is the server's newest first.
    public static func arrange(
        _ items: [MediaItem], sort: ShelfSort = .recent, filter: ShelfFilter = .all,
        search: String = "", states: [String: PlayState] = [:]
    ) -> [MediaItem] {
        let query = SearchQuery(search)
        let kept = items.filter { item in
            guard filter.matches(item.listeningState(states[item.uri])) else { return false }
            guard !query.words.isEmpty else { return true }
            return query.coversAll([item.name] + item.authors + item.narrators)
        }
        func ascending(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
        /// Sorts by a key and keeps the server's order among equals; items without a key go last.
        func ordered<Key: Comparable>(_ key: (MediaItem) -> Key?, descending: Bool = false) -> [MediaItem] {
            kept.enumerated().sorted { a, b in
                switch (key(a.element), key(b.element)) {
                case let (x?, y?) where x != y: return descending ? x > y : x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.offset < b.offset
                }
            }.map(\.element)
        }
        switch sort {
        case .recent:
            return kept
        case .oldest:
            return kept.reversed()
        case .shortest:
            return ordered { $0.duration.flatMap { $0 > 0 ? $0 : nil } }
        case .longest:
            return ordered({ $0.duration.flatMap { $0 > 0 ? $0 : nil } }, descending: true)
        case .progress:
            // Started books by how far they got, then new ones, finished ones last.
            return ordered { item -> Double in
                switch item.listeningState(states[item.uri]) {
                case .inProgress(let fraction): -fraction
                case .unplayed: 1
                case .finished: 2
                }
            }
        case .title:
            return kept.sorted { ascending($0.name, $1.name) }
        case .author:
            return kept.sorted {
                let a = $0.authors.first ?? "", b = $1.authors.first ?? ""
                return a == b ? ascending($0.name, $1.name) : ascending(a, b)
            }
        }
    }

    /// Episodes that are not finished, or all of them.
    public static func episodes(_ items: [MediaItem], unplayedOnly: Bool, states: [String: PlayState] = [:]) -> [MediaItem] {
        unplayedOnly ? items.filter { !$0.listeningState(states[$0.uri]).isFinished } : items
    }
}

// MARK: Show notes

/// Turns the simple HTML of descriptions and show notes into readable text.
public enum ShowNotes {
    /// Text with paragraphs, list bullets, emphasis and tappable links.
    public static func attributed(_ html: String) -> AttributedString {
        var builder = Builder()
        guard html.range(of: #"<[a-zA-Z/!]"#, options: .regularExpression) != nil else {
            builder.append(decodeEntities(html.trimmingCharacters(in: .whitespacesAndNewlines)))
            return builder.result
        }
        var rest = Substring(html)
        while let open = rest.firstIndex(of: "<") {
            builder.appendText(String(rest[..<open]))
            guard let close = rest[open...].firstIndex(of: ">") else {
                rest = rest[rest.endIndex...]
                break
            }
            builder.handle(tag: String(rest[rest.index(after: open)..<close]))
            rest = rest[rest.index(after: close)...]
        }
        builder.appendText(String(rest))
        return builder.result
    }

    /// The text alone, for summaries in rows.
    public static func plain(_ html: String) -> String {
        String(attributed(html).characters)
    }

    private struct Builder {
        private var out = AttributedString()
        private var bold = 0
        private var italic = 0
        private var skipped = 0
        private var links: [URL?] = []
        private var lists: [Int?] = []
        private var pendingBreaks = 0
        private var endsWithSpace = true

        var result: AttributedString {
            var copy = out
            while let last = copy.characters.last, last.isWhitespace, last != "\u{00A0}" {
                copy.characters.removeLast()
            }
            return copy
        }

        mutating func append(_ text: String) {
            guard !text.isEmpty else { return }
            if pendingBreaks > 0, !out.characters.isEmpty {
                while out.characters.last == " " { out.characters.removeLast() }
                out.append(AttributedString(String(repeating: "\n", count: pendingBreaks)))
            }
            pendingBreaks = 0
            var piece = AttributedString(text)
            var intent: InlinePresentationIntent = []
            if bold > 0 { intent.insert(.stronglyEmphasized) }
            if italic > 0 { intent.insert(.emphasized) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if let link = links.last ?? nil { piece.link = link }
            out.append(piece)
            endsWithSpace = text.last == " "
        }

        mutating func appendText(_ raw: String) {
            guard skipped == 0, !raw.isEmpty else { return }
            var collapsed = raw.replacing(/[ \t\r\n]+/, with: " ")
            if (endsWithSpace || pendingBreaks > 0), collapsed.hasPrefix(" ") { collapsed.removeFirst() }
            append(ShowNotes.decodeEntities(collapsed))
        }

        private mutating func lineBreak(_ count: Int) {
            pendingBreaks = max(pendingBreaks, count)
            endsWithSpace = true
        }

        mutating func handle(tag raw: String) {
            let closing = raw.hasPrefix("/")
            let body = raw.drop { $0 == "/" }
            let name = body.prefix { $0.isLetter || $0.isNumber }.lowercased()
            switch name {
            case "script", "style":
                skipped = max(0, skipped + (closing ? -1 : 1))
            case "br":
                if pendingBreaks > 0 { pendingBreaks += 1 } else { lineBreak(1) }
            case "p", "blockquote", "h1", "h2", "h3", "h4", "h5", "h6":
                lineBreak(2)
                if name.hasPrefix("h") { bold = max(0, bold + (closing ? -1 : 1)) }
            case "div", "tr", "section", "article":
                lineBreak(1)
            case "ul", "ol":
                if closing {
                    if !lists.isEmpty { lists.removeLast() }
                    lineBreak(lists.isEmpty ? 2 : 1)
                } else {
                    lineBreak(lists.isEmpty ? 2 : 1)
                    lists.append(name == "ol" ? 0 : nil)
                }
            case "li":
                lineBreak(1)
                guard !closing else { return }
                let indent = String(repeating: "    ", count: max(0, lists.count - 1))
                if let last = lists.last, let number = last {
                    lists[lists.count - 1] = number + 1
                    append("\(indent)\(number + 1). ")
                } else {
                    append("\(indent)• ")
                }
                endsWithSpace = true
            case "b", "strong":
                bold = max(0, bold + (closing ? -1 : 1))
            case "i", "em":
                italic = max(0, italic + (closing ? -1 : 1))
            case "a":
                if closing {
                    if !links.isEmpty { links.removeLast() }
                } else {
                    links.append(ShowNotes.href(in: String(body)))
                }
            default:
                break
            }
        }
    }

    /// The web address of an anchor tag; anything but http(s) and mailto is dropped.
    static func href(in tag: String) -> URL? {
        guard let match = tag.firstMatch(of: /href\s*=\s*(?:"([^"]*)"|'([^']*)')/.ignoresCase()) else { return nil }
        let raw = decodeEntities(String(match.1 ?? match.2 ?? "")).trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto"].contains(scheme) else { return nil }
        return url
    }

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»",
        "bdquo": "„", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "sbquo": "‚",
        "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß",
        "euro": "€", "copy": "©", "reg": "®", "trade": "™", "shy": "", "bull": "•", "middot": "·"
    ]

    /// Replaces named and numeric character references.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacing(/&(#[xX]?[0-9a-fA-F]+|[a-zA-Z]+);/) { match in
            let name = String(match.1)
            if name.hasPrefix("#") {
                let digits = name.dropFirst()
                let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.0)
            }
            return entities[name] ?? String(match.0)
        }
    }
}

// MARK: Automatic downloads

public enum AutoDownload {
    /// Choices offered in Settings; 0 switches it off.
    public static let choices = [0, 1, 2, 3, 5, 10]

    /// Of the `keep` newest episodes of one podcast, those not finished and not yet on the device; a heard one is not replaced by an older one.
    public static func due(_ episodes: [MediaItem], keep: Int, isFinished: (MediaItem) -> Bool, isPresent: (MediaItem) -> Bool) -> [MediaItem] {
        guard keep > 0 else { return [] }
        let newest = episodes.enumerated().map { (offset: $0.offset, date: $0.element.released, item: $0.element) }.sorted { a, b in
            switch (a.date, b.date) {
            case let (x?, y?) where x != y: x > y
            case (_?, nil): true
            case (nil, _?): false
            default: a.offset < b.offset
            }
        }.map(\.item)
        return newest.prefix(keep).filter { !isFinished($0) && !isPresent($0) }
    }
}

// MARK: Removing heard downloads

/// When a download goes once heard to the end.
public enum RemovalPolicy: Codable, Sendable, Hashable {
    case never
    case whenHeard
    case daysAfterHeard(Int)

    /// Choices offered in Settings, in this order.
    public static let choices: [RemovalPolicy] = [.never, .whenHeard, .daysAfterHeard(1), .daysAfterHeard(7), .daysAfterHeard(30)]

    /// Whether a download goes now; `heard` is when it was finished, nil when that is not known.
    public func isDue(finished: Bool, heard: Date?, now: Date = .now) -> Bool {
        guard finished else { return false }
        switch self {
        case .never: return false
        case .whenHeard: return true
        case .daysAfterHeard(let days):
            guard let heard else { return false }
            return now.timeIntervalSince(heard) >= Double(days) * 86_400
        }
    }
}

/// What one podcast does differently from the general settings; nil follows them.
public struct PodcastSettings: Codable, Sendable, Hashable {
    public var keep: Int?
    public var removal: RemovalPolicy?
    /// Playing speed for this podcast's episodes; nil plays at the general speed.
    public var speed: Double?
    /// Seconds an episode starts in when played from the top, past jingles and intros.
    public var skipIntro: Int?
    /// Percent of an episode from which it counts as heard; nil follows the general setting.
    public var finishAt: Int?
    /// Episodes listed oldest first, for series heard in order.
    public var oldestFirst: Bool?
    /// Seconds before the end where an episode stops and the next one starts, past credits and trailers.
    public var skipOutro: Int?
    /// Listed above the other podcasts.
    public var pinned: Bool?
    /// A notification for each new episode.
    public var notify: Bool?

    public init(keep: Int? = nil, removal: RemovalPolicy? = nil) {
        self.keep = keep
        self.removal = removal
    }

    public var isDefault: Bool {
        keep == nil && removal == nil && speed == nil && skipIntro == nil && finishAt == nil && oldestFirst == nil
            && skipOutro == nil && pinned == nil && notify == nil
    }

    /// Whether playing has reached the outro to skip; pieces shorter than twice the outro play through.
    public static func reachesOutro(position: Double, duration: Double, outro: Int?) -> Bool {
        guard let outro, outro > 0, duration >= Double(outro) * 2 else { return false }
        return duration - position <= Double(outro)
    }

    public func keep(general: Int) -> Int { keep ?? general }
    public func removal(general: RemovalPolicy) -> RemovalPolicy { removal ?? general }
}

/// Reads release dates as feeds and servers send them: with zone, with fractions of a second, without zone, or just the day.
enum ReleaseDate {
    private static let plain = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let local = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateTimeSeparator(.standard).time(includingFractionalSeconds: false)
    private static let day = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()

    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        return (try? plain.parse(raw)) ?? (try? fractional.parse(raw)) ?? (try? local.parse(raw)) ?? (try? day.parse(String(raw.prefix(10))))
    }
}

/// The page the player leads to for what plays: a track's album, an episode's show, a book's own page.
public enum PlayingOrigin: Hashable, Sendable {
    case album(MediaItem)
    case podcast
    case book(MediaItem)

    public static func of(_ item: MediaItem, collection: MediaItem?) -> PlayingOrigin? {
        switch item.mediaType {
        case .track:
            if let album = item.album { return .album(MediaItem(reference: album, as: .album)) }
            return collection?.mediaType == .album ? collection.map { .album($0) } : nil
        case .podcastEpisode: return .podcast
        case .audiobook: return .book(item)
        default: return nil
        }
    }
}

/// The page an item heard earlier opens: a track its album, everything else its own page; nil where there is none.
public enum ItemPage {
    public static func of(_ item: MediaItem) -> MediaItem? {
        switch item.mediaType {
        case .track: item.album.map { MediaItem(reference: $0, as: .album) }
        case .album, .artist, .playlist, .podcast, .podcastEpisode, .audiobook, .radio: item
        default: nil
        }
    }
}
