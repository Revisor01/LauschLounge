import Foundation

/// What was heard on this device: each item once, with when and how often it was started and finished.
public struct ListeningHistory: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public let item: MediaItem
        public var firstPlayed: Date
        public var lastPlayed: Date
        public var plays: Int
        public var finishes: Int
        public var lastFinished: Date?

        public var id: String { item.uri }
    }

    /// Newest first.
    public private(set) var entries: [Entry] = []

    /// A start soon after the last one of the same item is the same listening, such as after a pause.
    static let sameListening: TimeInterval = 30 * 60
    static let limit = 1000

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    public func entry(for uri: String) -> Entry? { entries.first { $0.item.uri == uri } }

    public mutating func started(_ item: MediaItem, at date: Date = .now) {
        if let index = entries.firstIndex(where: { $0.item.uri == item.uri }) {
            var entry = entries.remove(at: index)
            if date.timeIntervalSince(entry.lastPlayed) > Self.sameListening || entry.lastFinished.map({ $0 >= entry.lastPlayed }) == true {
                entry.plays += 1
            }
            entry.lastPlayed = date
            entries.insert(entry, at: 0)
        } else {
            entries.insert(Entry(item: item, firstPlayed: date, lastPlayed: date, plays: 1, finishes: 0), at: 0)
            if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        }
    }

    public mutating func finished(_ item: MediaItem, at date: Date = .now) {
        if entry(for: item.uri) == nil { started(item, at: date) }
        guard let index = entries.firstIndex(where: { $0.item.uri == item.uri }) else { return }
        // A finish reported twice for the same listening counts once.
        if let last = entries[index].lastFinished, last >= entries[index].lastPlayed { return }
        entries[index].finishes += 1
        entries[index].lastFinished = date
    }

    public mutating func remove(_ uri: String) { entries.removeAll { $0.item.uri == uri } }

    public mutating func clear() { entries = [] }

    /// Entries by calendar day, newest day first.
    public func byDay(calendar: Calendar = .current) -> [(day: Date, entries: [Entry])] {
        var days: [(day: Date, entries: [Entry])] = []
        for entry in entries {
            let day = calendar.startOfDay(for: entry.lastPlayed)
            if days.last?.day == day { days[days.count - 1].entries.append(entry) } else { days.append((day, [entry])) }
        }
        return days
    }
}
