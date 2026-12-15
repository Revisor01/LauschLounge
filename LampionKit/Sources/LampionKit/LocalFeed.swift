import Foundation
import CryptoKit

/// Podcasts this iPhone follows itself, without a music server.
public enum LocalFeed {
    /// The provider of items made from a feed; their covers load from the publisher directly.
    public static let provider = "feed"
    /// A feed keeps this many of its newest episodes, so a show with thousands stays small on disk.
    public static let episodeLimit = 300
    /// Raised when episodes keep something new from the feed; 2 keeps the show notes with their markup, 3 also those without chapter headings, 4 the transcript link.
    public static let format = 4
    /// Full show notes are large; only the newest episodes of a feed keep them.
    public static let notesKept = 30

    /// Feeds stored in an older format, set to be read again in full; nil when they are current.
    public static func readAgainIfOlder(_ subscriptions: [PodcastSubscription], storedFormat: Int) -> [PodcastSubscription]? {
        guard storedFormat < format, !subscriptions.isEmpty else { return nil }
        return subscriptions.map { subscription in
            var subscription = subscription
            subscription.validators = nil
            subscription.refreshed = nil
            return subscription
        }
    }

    public static func podcastURI(feed: URL) -> String {
        "feed://podcast/\(digest(feed.absoluteString))"
    }

    public static func episodeURI(feed: URL, episode id: String) -> String {
        "feed://episode/\(digest(feed.absoluteString + "\n" + id))"
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

/// A followed podcast with the episodes its feed listed last time.
public struct PodcastSubscription: Codable, Sendable, Hashable, Identifiable {
    public var feed: URL
    public var title: String
    public var author: String
    public var summary: String
    public var image: URL?
    public var link: URL?
    /// Newest first.
    public var episodes: [FeedEpisode]
    public var validators: FeedFetcher.Validators?
    public var refreshed: Date?
    public var added: Date

    public var id: String { feed.absoluteString }

    public init(feed: URL, title: String = "", added: Date = .now) {
        self.feed = feed
        self.title = title
        self.author = ""
        self.summary = ""
        self.episodes = []
        self.added = added
    }

    /// Takes what the feed says now; a feed without a title keeps the name it was added with.
    public mutating func apply(_ fresh: PodcastFeed, validators: FeedFetcher.Validators?, at date: Date = .now) {
        if !fresh.title.isEmpty { title = fresh.title }
        author = fresh.author
        summary = fresh.summary
        image = fresh.image ?? image
        link = fresh.link
        var seen = Set<String>()
        let unique = fresh.episodes.filter { seen.insert($0.id).inserted }
        episodes = Array(unique.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }.prefix(LocalFeed.episodeLimit))
        for index in episodes.indices.dropFirst(LocalFeed.notesKept) { episodes[index].notes = nil }
        self.validators = validators
        refreshed = date
    }

    public var uri: String { LocalFeed.podcastURI(feed: feed) }

    private var cover: MediaImage? {
        image.map { MediaImage(path: $0.absoluteString, provider: LocalFeed.provider, remotelyAccessible: true) }
    }

    /// The podcast as the podcast screens show it.
    public var mediaItem: MediaItem {
        MediaItem(
            itemId: feed.absoluteString, provider: LocalFeed.provider, name: title.isEmpty ? (feed.host() ?? feed.absoluteString) : title,
            uri: uri, mediaType: .podcast, images: cover.map { [$0] } ?? [],
            providerMappings: [ProviderMapping(itemId: feed.absoluteString, providerDomain: LocalFeed.provider, providerInstance: LocalFeed.provider)],
            publisher: author.isEmpty ? nil : author,
            details: ItemDetails(description: summary.isEmpty ? nil : summary, links: link.map { [ItemLink(type: "website", url: $0.absoluteString)] } ?? [])
        )
    }

    public func mediaItem(for episode: FeedEpisode) -> MediaItem {
        let reference = ItemReference(itemId: feed.absoluteString, provider: LocalFeed.provider, name: mediaItem.name, uri: uri, mediaType: .podcast, image: cover)
        return MediaItem(
            itemId: episode.id, provider: LocalFeed.provider, name: episode.title, uri: LocalFeed.episodeURI(feed: feed, episode: episode.id),
            mediaType: .podcastEpisode,
            images: episode.image.map { [MediaImage(path: $0.absoluteString, provider: LocalFeed.provider, remotelyAccessible: true)] } ?? [],
            duration: episode.duration,
            providerMappings: [ProviderMapping(itemId: episode.id, providerDomain: LocalFeed.provider, providerInstance: LocalFeed.provider, url: episode.audio.absoluteString)],
            podcast: reference,
            details: ItemDetails(
                description: episode.summary.isEmpty ? nil : episode.summary,
                chapters: episode.chapters,
                links: (episode.link.map { [ItemLink(type: "website", url: $0.absoluteString)] } ?? [])
                    + (episode.chaptersURL.map { [ItemLink(type: ItemLink.chapters, url: $0.absoluteString)] } ?? [])
                    + (episode.transcript.map { [ItemLink(type: ItemLink.transcriptPrefix + $0.type, url: $0.url.absoluteString)] } ?? []),
                releaseDate: episode.published.map { $0.ISO8601Format() },
                bytes: episode.bytes,
                notes: episode.notes
            ),
            trackNumber: episode.number, discNumber: episode.season
        )
    }

    public var episodeItems: [MediaItem] { episodes.map(mediaItem(for:)) }
}

public extension MediaItem {
    var isFromFeed: Bool { provider == LocalFeed.provider }

    /// The feed a Music Assistant podcast was subscribed with; its RSS provider keeps it as the item's ID.
    var subscribedFeed: URL? {
        guard mediaType == .podcast else { return nil }
        for mapping in providerMappings {
            guard let url = URL(string: mapping.itemId), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https", url.host() != nil else { continue }
            return url
        }
        return nil
    }

    /// Where a Music Assistant episode lives in a feed: its RSS provider names it "<feed> <guid>".
    var feedEpisodeKey: (feed: URL, id: String)? {
        guard mediaType == .podcastEpisode else { return nil }
        for mapping in providerMappings {
            guard let space = mapping.itemId.firstIndex(of: " ") else { continue }
            let feed = String(mapping.itemId[..<space])
            let id = String(mapping.itemId[mapping.itemId.index(after: space)...])
            guard let url = URL(string: feed), url.scheme?.hasPrefix("http") == true, !id.isEmpty else { continue }
            return (url, id)
        }
        return nil
    }
}

/// How far each feed episode was heard on this iPhone, by episode URI.
public struct LocalPlayStates: Codable, Sendable, Equatable {
    public private(set) var states: [String: PlayState] = [:]
    /// Wann ein Stand gesetzt wurde; fehlt in Dateien älterer Fassungen und für Stände von damals.
    private var changed: [String: Date]?

    public init() {}

    public subscript(uri: String) -> PlayState? {
        get { states[uri] }
        set { states[uri] = newValue }
    }

    /// Setzt einen Stand mit der Zeit, zu der er entstand, damit ein älterer von einem anderen Gerät ihn nicht ersetzt.
    public mutating func set(_ state: PlayState, for uri: String, at date: Date) {
        states[uri] = state
        if changed == nil { changed = [:] }
        changed?[uri] = date
    }

    /// Die Stände mit ihrer Zeit für den Abgleich über iCloud; ohne Zeit gelten sie als die ältesten.
    public var stamped: [String: Stamped<PlayState>] {
        var result: [String: Stamped<PlayState>] = [:]
        for (uri, state) in states { result[uri] = Stamped(state, updated: changed?[uri] ?? .distantPast) }
        return result
    }

    /// Übernimmt von einem anderen Gerät nur, was später gesetzt wurde als der Stand hier.
    /// - Returns: ob sich hier etwas geändert hat.
    @discardableResult
    public mutating func take(_ incoming: [String: Stamped<PlayState>]) -> Bool {
        var times = changed ?? [:]
        var changedAny = false
        for (uri, entry) in incoming {
            guard let value = entry.value, entry.updated > (times[uri] ?? .distantPast) else { continue }
            states[uri] = value
            times[uri] = entry.updated
            changedAny = true
        }
        if changedAny { changed = times }
        return changedAny
    }

    /// Takes over what Music Assistant knew of the same episodes, without overwriting anything heard here.
    /// - Returns: how many episodes got a state.
    @discardableResult
    public mutating func adopt(from episodes: [MediaItem]) -> Int {
        var count = 0
        for episode in episodes {
            guard let key = episode.feedEpisodeKey else { continue }
            let state = episode.playState
            guard state.fullyPlayed == true || (state.resumePositionMs ?? 0) > 0 else { continue }
            let uri = LocalFeed.episodeURI(feed: key.feed, episode: key.id)
            guard states[uri] == nil else { continue }
            states[uri] = state
            count += 1
        }
        return count
    }

    /// Lays changes made before the stored states were read over them, so neither side is lost.
    public mutating func merge(_ early: [String: PlayState]) {
        for (uri, state) in early { states[uri] = state }
    }

    /// Reads the stored file; `unreadable` when there was a file that could not be decoded, which must then not be overwritten.
    public static func read(_ data: Data?) -> (states: LocalPlayStates, unreadable: Bool) {
        guard let data else { return (LocalPlayStates(), false) }
        guard let states = try? JSONDecoder().decode(LocalPlayStates.self, from: data) else { return (LocalPlayStates(), true) }
        return (states, false)
    }

    /// Forgets episodes no feed lists anymore.
    public mutating func keep(only uris: Set<String>) {
        states = states.filter { uris.contains($0.key) }
        changed = changed?.filter { uris.contains($0.key) }
    }
}
