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
