import Foundation

/// How far playback steps back when it goes on after a pause, the longer the pause the further.
public enum AutoRewind {
    /// Seconds back after a pause of this length.
    public static func seconds(afterPause pause: TimeInterval) -> Double {
        switch pause {
        case ..<10: 0
        case ..<300: 3
        case ..<3_600: 10
        case ..<86_400: 20
        default: 30
        }
    }

    /// Close to a chapter's start it goes on from that start; stepping back never leaves the chapter playing.
    public static let chapterStartReach: Double = 15

    /// Where to go on from: `back` seconds earlier, held at the start of the chapter.
    public static func target(position: Double, back: Double, chapters: [Chapter]) -> Double {
        let wanted = max(0, position - max(0, back))
        guard let chapter = chapters.current(at: position) else { return wanted }
        if position - chapter.start < chapterStartReach { return chapter.start }
        return max(chapter.start, wanted)
    }
}

/// Taps on skip in quick succession reach further each time.
public struct SkipAcceleration: Sendable {
    /// Taps closer together than this count as one run.
    public static let window: TimeInterval = 1.2

    private var last: Date?
    private var run = 0

    public init() {}

    /// The factor for a tap at `now`: once, twice, then double, from the fifth tap fourfold.
    public mutating func factor(at now: Date) -> Int {
        if let last, now.timeIntervalSince(last) < Self.window { run += 1 } else { run = 1 }
        last = now
        switch run {
        case ...2: return 1
        case ...4: return 2
        default: return 4
        }
    }
}

/// The sleep timer lowers the volume over its last seconds instead of stopping at full loudness.
public enum SleepFade {
    public static let length: Double = 10

    /// The share of the volume with `left` seconds to go.
    public static func volume(secondsLeft left: Double) -> Float {
        guard left < length else { return 1 }
        return Float(max(0, left) / length)
    }
}

/// A sleep timer that ran out comes back when listening goes on soon after.
public enum SleepRestart {
    public static let within: TimeInterval = 300

    public static func applies(endedAt: Date?, resumedAt now: Date) -> Bool {
        guard let endedAt else { return false }
        let gap = now.timeIntervalSince(endedAt)
        return gap >= 0 && gap <= within
    }
}

/// The clock of the chapter playing instead of the whole item, for the lock screen and the car.
public struct ChapterClock: Equatable, Sendable {
    public let elapsed: Double
    public let duration: Double
    public let name: String
    public let number: Int
    public let count: Int

    public static func at(_ position: Double, chapters: [Chapter], duration: Double?) -> ChapterClock? {
        guard let index = chapters.index(at: position), let end = chapters.end(of: index, duration: duration) else { return nil }
        let chapter = chapters[index]
        let length = end - chapter.start
        guard length > 0 else { return nil }
        return ChapterClock(
            elapsed: min(max(0, position - chapter.start), length), duration: length,
            name: chapter.name, number: index + 1, count: chapters.count
        )
    }
}

/// Which stored files go when a folder grows past its limit: the longest unused first, down to nine tenths of it.
public enum CacheTrim {
    public struct File: Sendable, Equatable {
        public let url: URL
        public let bytes: Int64
        public let used: Date

        public init(url: URL, bytes: Int64, used: Date) {
            self.url = url
            self.bytes = bytes
            self.used = used
        }
    }

    public static func victims(_ files: [File], limit: Int64) -> [URL] {
        var total = files.reduce(0) { $0 + $1.bytes }
        guard limit > 0, total > limit else { return [] }
        let goal = limit / 10 * 9
        var out: [URL] = []
        for file in files.sorted(by: { $0.used < $1.used }) {
            guard total > goal else { break }
            out.append(file.url)
            total -= file.bytes
        }
        return out
    }
}

/// What the file playing is made of, for the information sheet in the player.
public struct MediaFacts: Equatable, Sendable {
    public var isDownload: Bool
    public var codec: String?
    public var container: String?
    public var bitrate: Int?
    public var channels: Int?
    public var sampleRate: Double?
    public var bytes: Int64?

    public init(isDownload: Bool, codec: String? = nil, container: String? = nil, bitrate: Int? = nil, channels: Int? = nil, sampleRate: Double? = nil, bytes: Int64? = nil) {
        self.isDownload = isDownload
        self.codec = codec
        self.container = container
        self.bitrate = bitrate
        self.channels = channels
        self.sampleRate = sampleRate
        self.bytes = bytes
    }

    /// The common name of an audio format code, such as aac for 'aac '.
    public static func codecName(_ code: UInt32) -> String {
        switch code {
        case 0x6161_6320: return "aac" // 'aac '
        case 0x2E6D_7033: return "mp3" // '.mp3'
        case 0x2E6D_7032: return "mp2"
        case 0x6F70_7573: return "opus"
        case 0x666C_6163: return "flac"
        case 0x616C_6163: return "alac"
        case 0x6C70_636D: return "pcm"
        case 0x6163_2D33: return "ac-3"
        case 0x6563_2D33: return "e-ac-3"
        case 0x7661_7262: return "vorbis"
        default:
            let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
            let text = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? ""
            return text.isEmpty ? "?" : text.lowercased()
        }
    }

    /// The container a server names in its content type.
    public static func container(mime: String) -> String? {
        switch mime.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "audio/mpeg", "audio/mp3": "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": "m4a"
        case "audio/x-m4b", "audio/m4b": "m4b"
        case "audio/aac": "aac"
        case "audio/flac", "audio/x-flac": "flac"
        case "audio/ogg": "ogg"
        case "audio/opus": "opus"
        case "audio/wav", "audio/x-wav": "wav"
        default: nil
        }
    }

    /// The container from the file name, without a query or token behind it.
    public static func container(of url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        return ext.isEmpty ? nil : ext
    }
}

/// Speeds of single books, set in the player apart from the speed for everything else.
public struct OwnSpeeds: Codable, Equatable, Sendable {
    public private(set) var speeds: [String: Double] = [:]

    public init() {}

    public func speed(of uri: String) -> Double? { speeds[uri] }

    /// Keeps a speed for the book; nil gives it back to the general speed.
    public mutating func set(_ speed: Double?, for uri: String) {
        guard let speed, speed > 0 else { speeds[uri] = nil; return }
        speeds[uri] = speed
    }
}

/// Links to share an episode: its web page, or its audio at a point in time as a media fragment.
public enum EpisodeShare {
    public static func page(of episode: MediaItem) -> URL? {
        episode.details.links.first { $0.type == "website" }.flatMap { URL(string: $0.url) }
    }

    public static func audio(of episode: MediaItem) -> URL? {
        episode.providerMappings.lazy.compactMap { $0.url.flatMap(URL.init(string:)) }.first { $0.scheme?.hasPrefix("http") == true }
    }

    /// The audio from a second on; browsers and many players start there.
    public static func audio(of episode: MediaItem, at seconds: Double) -> URL? {
        guard let audio = audio(of: episode), var parts = URLComponents(url: audio, resolvingAgainstBaseURL: false) else { return nil }
        parts.fragment = "t=\(max(0, Int(seconds)))"
        return parts.url
    }
}

/// Narrows all books down to what lies on the device, a language or a genre.
public struct BookFilter: Equatable, Sendable {
    public var downloadedOnly = false
    public var language: String?
    public var genre: String?

    public init(downloadedOnly: Bool = false, language: String? = nil, genre: String? = nil) {
        self.downloadedOnly = downloadedOnly
        self.language = language
        self.genre = genre
    }

    public var isActive: Bool { downloadedOnly || language != nil || genre != nil }

    public func apply(_ books: [MediaItem], downloaded: Set<String>) -> [MediaItem] {
        books.filter { book in
            (!downloadedOnly || downloaded.contains(book.uri))
                && (language.map { Self.same(book.details.language, $0) } ?? true)
                && (genre.map { wanted in book.details.genres.contains { Self.same($0, wanted) } } ?? true)
        }
    }

    /// The languages of the books, the most frequent first, each written as the library writes it most.
    public static func languages(_ books: [MediaItem]) -> [String] {
        ranked(books.compactMap(\.details.language))
    }

    public static func genres(_ books: [MediaItem]) -> [String] {
        ranked(books.flatMap(\.details.genres))
    }

    private static func ranked(_ values: [String]) -> [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for value in values {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            counts[key, default: (trimmed, 0)].count += 1
        }
        return counts.values.sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }.map(\.name)
    }

    private static func same(_ value: String?, _ wanted: String) -> Bool {
        value?.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(wanted) == .orderedSame
    }
}

/// Whether playback goes on by itself after the system paused it, such as for a call or speech on AirPods.
public struct InterruptionResume: Sendable, Equatable {
    private var systemPaused = false
    private var interruption = false

    public init() {}

    public mutating func began() { interruption = true }

    /// Playback stopped without the listener's doing.
    public mutating func pausedBySystem() { systemPaused = true }

    /// The listener paused or played themselves; whatever comes after the interruption is theirs.
    public mutating func listenerActed() {
        systemPaused = false
        interruption = false
    }

    /// The interruption is over; true when playback should go on.
    public mutating func ended(mayResume: Bool) -> Bool {
        defer { listenerActed() }
        return interruption && systemPaused && mayResume
    }
}

/// Merkt sich eine Pause für das Zurückspulen beim Weiterhören; ein Sprung an eine gewählte Stelle vergisst sie.
public struct PauseMark: Sendable, Equatable {
    private var pausedAt: Date?
    private var interrupted = false

    public init() {}

    public mutating func paused(at date: Date) { pausedAt = date }

    public mutating func interruptionBegan() { interrupted = true }

    /// Wer eine Stelle oder ein anderes Stück wählt, will genau dort beginnen.
    public mutating func jumped() {
        pausedAt = nil
        interrupted = false
    }

    /// Dauer der jetzt endenden Pause, nil ohne Pause, und ob eine Unterbrechung hineinfiel.
    public mutating func resumed(at date: Date) -> (pause: TimeInterval?, interrupted: Bool) {
        defer { jumped() }
        return (pausedAt.map { date.timeIntervalSince($0) }, interrupted)
    }
}

/// What the player does when its own item is marked heard from outside, so its position does not undo the mark.
public enum MarkedHeard: Equatable, Sendable {
    case ignore
    case keepPlaying
    case clear

    public static func action(isCurrent: Bool, isPlaying: Bool) -> MarkedHeard {
        guard isCurrent else { return .ignore }
        return isPlaying ? .keepPlaying : .clear
    }
}

/// Was am Ende der Reihe im Player bleibt.
public enum QueueEnd {
    /// Gehörtes ist erledigt; Musik bleibt liegen, weil ähnliche Titel noch nachkommen können.
    public static func clearsPlayer(after type: MediaType) -> Bool {
        type == .audiobook || type == .podcastEpisode
    }
}
