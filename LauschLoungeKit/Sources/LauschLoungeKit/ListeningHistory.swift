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
        /// Seconds heard, summed over all listenings; histories from before it was kept have none.
        public var listened: Double?
        /// When the latest listening began; a resume within it moves only `lastPlayed`.
        public var listeningBegan: Date?

        public var id: String { item.uri }
        /// The start of the latest listening; histories from before it was kept have only the last start.
        public var began: Date { listeningBegan ?? lastPlayed }

        /// Time heard: the counted seconds, but at least every finished listening in full plus the part heard of the current one,
        /// so entries from before the counting show a time too.
        public func heardSeconds(inProgress: Double = 0) -> Double {
            let fromProgress = Double(finishes) * (item.duration ?? 0) + max(0, inProgress)
            return max(listened ?? 0, fromProgress)
        }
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
                entry.listeningBegan = date
            } else {
                entry.listeningBegan = entry.began
            }
            entry.lastPlayed = date
            entries.insert(entry, at: 0)
        } else {
            entries.insert(Entry(item: item, firstPlayed: date, lastPlayed: date, plays: 1, finishes: 0, listeningBegan: date), at: 0)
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

    /// Adds time heard to an item already in the history.
    public mutating func addListened(_ seconds: Double, to uri: String) {
        guard seconds > 0, let index = entries.firstIndex(where: { $0.item.uri == uri }) else { return }
        entries[index].listened = (entries[index].listened ?? 0) + seconds
    }

    public mutating func remove(_ uri: String) { entries.removeAll { $0.item.uri == uri } }

    public mutating func clear() { entries = [] }

    /// Books last finished since a date: how many and their whole length.
    public func finishedBooks(since date: Date) -> (count: Int, seconds: Double) {
        let books = entries.filter { $0.item.mediaType == .audiobook && ($0.lastFinished.map { $0 >= date } ?? false) }
        return (books.count, books.reduce(0) { $0 + ($1.item.duration ?? 0) })
    }

    /// A listening recorded elsewhere, such as on another player of the same server.
    public struct Heard: Sendable, Equatable {
        public let item: MediaItem
        public let started: Date
        public let ended: Date

        public init(item: MediaItem, started: Date, ended: Date) {
            self.item = item
            self.started = started
            self.ended = ended
        }
    }

    /// This history with listenings from elsewhere added; those before `forgotten` of their item stay out.
    public func merging(_ heard: [Heard], forgotten: (String) -> Date? = { _ in nil }) -> ListeningHistory {
        let byItem = Dictionary(grouping: heard.filter { h in forgotten(h.item.uri).map { h.started > $0 } ?? true }, by: \.item.uri)
        guard !byItem.isEmpty else { return self }
        var merged = Dictionary(uniqueKeysWithValues: entries.map { ($0.item.uri, $0) })
        for (uri, listenings) in byItem {
            let sorted = listenings.sorted { $0.started < $1.started }
            var plays = 0
            var lastEnd: Date?
            var latestBegan = sorted[0].started
            for listening in sorted {
                if lastEnd.map({ listening.started.timeIntervalSince($0) > Self.sameListening }) ?? true {
                    plays += 1
                    latestBegan = listening.started
                }
                lastEnd = max(lastEnd ?? listening.ended, listening.ended)
            }
            let first = sorted[0].started, last = lastEnd ?? first
            let seconds = sorted.reduce(0) { $0 + max(0, $1.ended.timeIntervalSince($1.started)) }
            if var entry = merged[uri] {
                entry.firstPlayed = min(entry.firstPlayed, first)
                entry.lastPlayed = max(entry.lastPlayed, last)
                entry.plays += plays
                entry.listeningBegan = max(entry.began, latestBegan)
                if seconds > 0 { entry.listened = (entry.listened ?? 0) + seconds }
                merged[uri] = entry
            } else {
                merged[uri] = Entry(item: sorted[0].item, firstPlayed: first, lastPlayed: last, plays: plays, finishes: 0,
                                    listened: seconds > 0 ? seconds : nil, listeningBegan: latestBegan)
            }
        }
        return ListeningHistory(entries: Array(merged.values.sorted { $0.lastPlayed > $1.lastPlayed }.prefix(Self.limit)))
    }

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
