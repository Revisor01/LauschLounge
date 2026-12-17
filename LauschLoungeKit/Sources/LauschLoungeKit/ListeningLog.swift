import Foundation

/// How long this device played, by day and kind of media.
public struct ListeningLog: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case music, audiobook, podcast, radio
    }

    /// Seconds by day ("2026-12-04") and kind.
    public private(set) var days: [String: [String: Double]] = [:]

    /// Without a report for longer than this the app was not running, so the gap does not count.
    public static let longestStep: TimeInterval = 90

    public init(days: [String: [String: Double]] = [:]) {
        self.days = days
    }

    /// Adds the time played between two reports, split at midnight.
    public mutating func add(from start: Date, to end: Date, kind: Kind, calendar: Calendar = .current) {
        var from = max(start, end.addingTimeInterval(-Self.longestStep))
        while from < end {
            let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: from)) ?? end
            let until = min(end, midnight)
            days[Self.key(for: from, calendar: calendar), default: [:]][kind.rawValue, default: 0] += until.timeIntervalSince(from)
            from = until
        }
    }

    public func seconds(on day: Date, calendar: Calendar = .current) -> [Kind: Double] {
        var result: [Kind: Double] = [:]
        for (kind, seconds) in days[Self.key(for: day, calendar: calendar)] ?? [:] {
            if let kind = Kind(rawValue: kind) { result[kind] = seconds }
        }
        return result
    }

    /// All time by kind.
    public var byKind: [Kind: Double] {
        var result: [Kind: Double] = [:]
        for day in days.values {
            for (kind, seconds) in day { if let kind = Kind(rawValue: kind) { result[kind, default: 0] += seconds } }
        }
        return result
    }

    /// Seconds by day, all kinds together.
    public var totals: [String: Double] { days.mapValues { $0.values.reduce(0, +) } }

    public mutating func clear() { days = [:] }

    public static func key(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// The figures above the history: this device and other players together.
public struct ListeningSummary: Sendable, Equatable {
    public struct Day: Sendable, Equatable {
        public let day: Date
        public let seconds: Double
    }

    public let today: Double
    public let week: Double
    public let total: Double
    /// Days in a row with at least a minute heard, up to today or, if nothing yet today, up to yesterday.
    public let streak: Int
    /// The last seven days, oldest first.
    public let lastWeek: [Day]
    /// This device's time by kind; other players' time is `elsewhere`.
    public let byKind: [ListeningLog.Kind: Double]
    public let elsewhere: Double
    /// The weekday with the most time, as `Calendar` counts them (1 is Sunday).
    public let favoriteWeekday: Int?
    public let longestDay: Day?

    static let countsAsDay: Double = 60

    /// `elsewhereDays` are other players' seconds by day key, `elsewhereTotal` their all-time sum.
    public init(log: ListeningLog, elsewhereDays: [String: Double] = [:], elsewhereTotal: Double = 0,
                now: Date = .now, calendar: Calendar = .current) {
        var days = log.totals
        for (key, seconds) in elsewhereDays { days[key, default: 0] += seconds }
        let todayStart = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: -offset, to: todayStart) ?? todayStart }
        func seconds(_ date: Date) -> Double { days[ListeningLog.key(for: date, calendar: calendar)] ?? 0 }

        lastWeek = (0..<7).reversed().map { Day(day: day($0), seconds: seconds(day($0))) }
        today = seconds(todayStart)
        week = lastWeek.reduce(0) { $0 + $1.seconds }
        byKind = log.byKind
        elsewhere = max(elsewhereTotal, elsewhereDays.values.reduce(0, +))
        total = byKind.values.reduce(0, +) + elsewhere

        var run = 0
        var offset = today >= Self.countsAsDay ? 0 : 1
        while seconds(day(offset)) >= Self.countsAsDay {
            run += 1
            offset += 1
        }
        streak = run

        let parser = DateFormatter()
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        var weekdays: [Int: Double] = [:]
        var longest: Day?
        for (key, seconds) in days where seconds > 0 {
            guard let date = parser.date(from: key) else { continue }
            weekdays[calendar.component(.weekday, from: date), default: 0] += seconds
            if longest.map({ seconds > $0.seconds || seconds == $0.seconds && date > $0.day }) ?? true {
                longest = Day(day: date, seconds: seconds)
            }
        }
        favoriteWeekday = weekdays.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key
        longestDay = longest
    }
}
