import Foundation

/// What happened to playback and when, so a stop can be traced to its cause afterwards.
public struct PlaybackJournal: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case started, paused, resumed, ended, stalled, failed, interrupted, route, app
    }

    public struct Entry: Codable, Equatable, Sendable {
        public let date: Date
        public let kind: Kind
        public let detail: String

        public init(date: Date, kind: Kind, detail: String) {
            self.date = date
            self.kind = kind
            self.detail = detail
        }
    }

    public static let limit = 300

    /// Newest last.
    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public mutating func note(_ kind: Kind, _ detail: String, at date: Date = .now) {
        entries.append(Entry(date: date, kind: kind, detail: detail))
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    public mutating func clear() {
        entries = []
    }

    /// One line per entry, newest first, for sharing.
    public func text(timeZone: TimeZone = .current) -> String {
        let format = Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day().time(includingFractionalSeconds: false)
        return entries.reversed().map { "\($0.date.formatted(format)) \($0.kind.rawValue): \($0.detail)" }.joined(separator: "\n")
    }
}
