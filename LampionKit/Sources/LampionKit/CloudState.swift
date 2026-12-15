import Foundation

/// A value with the time it was last set; a removal is kept as a mark, so another device learns of it.
public struct Stamped<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var value: Value?
    public var updated: Date

    public init(_ value: Value?, updated: Date) {
        self.value = value
        self.updated = updated
    }

    public var isRemoved: Bool { value == nil }
}

/// What the devices of one listener share through iCloud: followed feeds, where episodes stand, favorite stations.
public struct CloudState: Codable, Sendable, Equatable {
    /// Feed address to title.
    public var feeds: [String: Stamped<String>] = [:]
    /// Episode address to how far it was heard.
    public var episodes: [String: Stamped<PlayState>] = [:]
    /// Station address to the station.
    public var stations: [String: Stamped<MediaItem>] = [:]
    /// Bookmarks of episodes, by second and episode address.
    public var bookmarks: [String: Stamped<Bookmark>] = [:]

    public init() {}

    /// Takes every entry the other side changed later; ties keep what is here.
    /// - Returns: whether anything changed here.
    @discardableResult
    public mutating func merge(_ other: CloudState) -> Bool {
        let before = self
        feeds = Self.merged(feeds, other.feeds)
        episodes = Self.merged(episodes, other.episodes)
        stations = Self.merged(stations, other.stations)
        bookmarks = Self.merged(bookmarks, other.bookmarks)
        return self != before
    }

    /// Der Episodenstand reist als ein Wert durch iCloud; ein anderes Gerät kann dabei Neueres von hier ersetzt haben.
    /// - Returns: ob sich hier etwas geändert hat.
    @discardableResult
    public mutating func mergeEpisodes(_ mine: [String: Stamped<PlayState>]) -> Bool {
        let merged = Self.merged(episodes, mine)
        guard merged != episodes else { return false }
        episodes = merged
        return true
    }

    static func merged<Value>(_ mine: [String: Stamped<Value>], _ theirs: [String: Stamped<Value>]) -> [String: Stamped<Value>] {
        mine.merging(theirs) { here, there in there.updated > here.updated ? there : here }
    }

    /// Keeps the newest entries, so the state stays well below the store's limit; removal marks go first.
    public mutating func trim(episodes limit: Int = 1500, marksOlderThan age: TimeInterval = 90 * 86_400, now: Date = .now) {
        let cutoff = now.addingTimeInterval(-age)
        feeds = feeds.filter { !$0.value.isRemoved || $0.value.updated > cutoff }
        stations = stations.filter { !$0.value.isRemoved || $0.value.updated > cutoff }
        episodes = episodes.filter { !$0.value.isRemoved || $0.value.updated > cutoff }
        bookmarks = bookmarks.filter { !$0.value.isRemoved || $0.value.updated > cutoff }
        if episodes.count > limit {
            let kept = episodes.sorted { $0.value.updated > $1.value.updated }.prefix(limit)
            episodes = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
    }

    /// Feeds followed, by address, with their title.
    public var followed: [URL: String] {
        var result: [URL: String] = [:]
        for (address, entry) in feeds {
            if let title = entry.value, let url = URL(string: address) { result[url] = title }
        }
        return result
    }

    /// Favorite stations in the order they were added.
    public var favoriteStations: [MediaItem] {
        stations.values.filter { !$0.isRemoved }.sorted { $0.updated < $1.updated }.compactMap(\.value)
    }

    /// What has to change on this device so it matches the state: feeds to follow and to drop.
    public func feedChanges(subscribed: Set<URL>) -> (follow: [URL: String], drop: Set<URL>) {
        let wanted = followed
        let follow = wanted.filter { !subscribed.contains($0.key) }
        let removed = Set(feeds.compactMap { $0.value.isRemoved ? URL(string: $0.key) : nil })
        return (follow, subscribed.intersection(removed))
    }
}
