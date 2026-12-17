import Foundation
import Observation
import LauschLoungeKit

/// The podcasts this iPhone follows itself: kept on disk, refreshed straight from the publishers' feeds.
@MainActor
@Observable
final class LocalPodcastStore {
    private(set) var subscriptions: [PodcastSubscription] = []
    private(set) var states = LocalPlayStates()
    private(set) var loaded = false
    /// Changes made before the stored states were read.
    @ObservationIgnored private var early: [String: Stamped<PlayState>] = [:]
    /// Writes in the order they were asked for, so an older snapshot never lands after a newer one.
    @ObservationIgnored private let writer = DispatchQueue(label: "podcasts.store.writer", qos: .utility)
    private(set) var refreshing = false
    /// Set while feeds load; how many have answered.
    private(set) var progress: SyncProgress?
    /// Why a feed could not be read last time, by feed address.
    private(set) var failures: [String: String] = [:]

    private(set) var podcasts: [MediaItem] = []
    /// The newest episode of each show, newest first.
    private(set) var latestEpisodes: [MediaItem] = []
    private(set) var allEpisodes: [MediaItem] = []
    @ObservationIgnored private var episodesOfPodcast: [String: [MediaItem]] = [:]
    @ObservationIgnored private var podcastOfEpisode: [String: MediaItem] = [:]
    @ObservationIgnored private var episodeByURI: [String: MediaItem] = [:]
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    /// Called once the episodes are known or have changed, so new ones can be downloaded.
    @ObservationIgnored var onEpisodes: (() -> Void)?
    /// Hears of every change made here, so the other devices learn of it.
    @ObservationIgnored var cloud: CloudSync?
    @ObservationIgnored private let fetcher = FeedFetcher()

    /// Feeds change a few times a day; a visit within this time shows what is stored.
    private let freshness: TimeInterval = 30 * 60

    private let folder: URL
    private var subscriptionsFile: URL { folder.appending(path: "subscriptions.json") }
    private var statesFile: URL { folder.appending(path: "states.json") }

    init(folder: URL = ActiveProfile.support.appending(path: "Podcasts")) {
        self.folder = folder
    }

    var isEmpty: Bool { subscriptions.isEmpty }

    /// The owner's shows, for taking over into a child's profile.
    nonisolated static func ownerSubscriptions() -> [PodcastSubscription] {
        let file = ProfileScope.folder(.applicationSupportDirectory, for: ListenerProfile.mainId).appending(path: "Podcasts/subscriptions.json")
        return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([PodcastSubscription].self, from: $0) } ?? []
    }

    /// Reads what was stored, off the main thread: a few dozen shows with their episodes are megabytes.
    func load() async {
        guard !loaded else { return }
        let subscriptionsFile = subscriptionsFile, statesFile = statesFile
        let stored = await Task.detached(priority: .userInitiated) {
            let decoder = JSONDecoder()
            let subscriptions = (try? Data(contentsOf: subscriptionsFile)).flatMap { try? decoder.decode([PodcastSubscription].self, from: $0) } ?? []
            let states = LocalPlayStates.read(try? Data(contentsOf: statesFile))
            if states.unreadable {
                // Kept aside rather than overwritten by the next save; the marks in it can still be recovered.
                let aside = statesFile.deletingLastPathComponent().appending(path: "states-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: statesFile, to: aside)
            }
            return (subscriptions, states.states)
        }.value
        guard !loaded else { return }
        subscriptions = stored.0
        var loadedStates = stored.1
        loadedStates.take(early)
        states = loadedStates
        loaded = true
        if !early.isEmpty {
            early = [:]
            saveStates()
        }
        let defaults = ActiveProfile.defaults
        if let again = LocalFeed.readAgainIfOlder(subscriptions, storedFormat: defaults.integer(forKey: Self.formatKey)) {
            subscriptions = again
            changed()
        } else {
            rebuild()
        }
        defaults.set(LocalFeed.format, forKey: Self.formatKey)
        onEpisodes?()
    }

    private static let formatKey = "podcasts.feedFormat"

    // MARK: Lookup

    func episodes(of podcast: MediaItem) -> [MediaItem] { episodesOfPodcast[podcast.uri] ?? [] }

    func podcast(of episode: MediaItem) -> MediaItem {
        if let known = podcastOfEpisode[episode.uri] { return known }
        let reference = episode.podcast
        return podcasts.first { $0.uri == reference?.uri } ?? MediaItem(
            itemId: reference?.itemId ?? episode.itemId, provider: LocalFeed.provider, name: reference?.name ?? "",
            uri: reference?.uri ?? episode.uri, mediaType: .podcast, images: reference?.image.map { [$0] } ?? []
        )
    }

    func episode(uri: String) -> MediaItem? { episodeByURI[uri] }

    func isSubscribed(_ feed: URL) -> Bool { subscriptions.contains { $0.feed == feed } }

    func subscription(of podcast: MediaItem) -> PodcastSubscription? { subscriptions.first { $0.uri == podcast.uri } }

    // MARK: Subscribing

    /// Follows a feed; it is read first, so an address that is no podcast fails right away.
    @discardableResult
    func subscribe(_ feed: URL) async throws -> MediaItem {
        await load()
        if let known = subscriptions.first(where: { $0.feed == feed }) { return known.mediaItem }
        guard case .updated(let fresh, let validators) = try await fetcher.fetch(feed) else { throw FeedError.notAFeed }
        var subscription = PodcastSubscription(feed: feed, title: fresh.title)
        subscription.apply(fresh, validators: validators)
        subscriptions.append(subscription)
        cloud?.followed(feed, title: subscription.title)
        changed()
        return subscription.mediaItem
    }

    /// Follows every feed of a list at once; they fill in as the refresh reaches them.
    /// - Returns: how many were new.
    @discardableResult
    func subscribe(_ entries: [OPML.Entry], reportsToCloud: Bool = true) async -> Int {
        await load()
        let new = entries.filter { !isSubscribed($0.feed) }
        guard !new.isEmpty else { return 0 }
        subscriptions += new.map { PodcastSubscription(feed: $0.feed, title: $0.title) }
        if reportsToCloud { for entry in new { cloud?.followed(entry.feed, title: entry.title) } }
        changed()
        // New shows have never been read, so the refresh takes them; the list shows its progress meanwhile.
        Task { await refresh() }
        return new.count
    }

    /// Takes over the shows and what was heard of them from Music Assistant.
    /// - Returns: how many shows were new; shows without a feed stay behind.
    @discardableResult
    func adopt(podcasts: [MediaItem], episodes: [MediaItem]) async -> Int {
        let entries = podcasts.compactMap { podcast in podcast.subscribedFeed.map { OPML.Entry(title: podcast.name, feed: $0) } }
        if states.adopt(from: episodes) > 0 { saveStates() }
        return await subscribe(entries)
    }

    func unsubscribe(_ podcast: MediaItem) {
        if let feed = subscription(of: podcast)?.feed { cloud?.dropped(feed) }
        subscriptions.removeAll { $0.uri == podcast.uri }
        failures[podcast.itemId] = nil
        changed()
    }

    /// A show another device dropped.
    func unsubscribe(feed: URL) {
        guard isSubscribed(feed) else { return }
        subscriptions.removeAll { $0.feed == feed }
        changed()
    }

    /// The shows as an OPML file, for another podcast app.
    func opml() -> Data {
        OPML.document(title: String(localized: "Listen Lounge"), entries: subscriptions.map { OPML.Entry(title: $0.title, feed: $0.feed) })
    }

    // MARK: Refresh

    /// Asks every feed whether it changed; the refresh belongs to the store, so leaving the screen does not cut it off.
    func refresh(force: Bool = false) async {
        await load()
        if let refreshTask { return await refreshTask.value }
        guard !subscriptions.isEmpty else { return }
        let due = subscriptions.filter { force || $0.refreshed.map { Date.now.timeIntervalSince($0) > freshness } ?? true }
        guard !due.isEmpty else { return }
        let task = Task { await fetch(due) }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    private func fetch(_ due: [PodcastSubscription]) async {
        refreshing = true
        progress = SyncProgress(total: due.count)
        defer {
            refreshing = false
            progress = nil
        }
        let fetcher = fetcher
        let jobs = due.map { ($0.feed, $0.validators) }
        // Publishers are many different servers; six at a time keeps a large list quick without flooding the phone.
        let results = await boundedMap(jobs, width: 6, progress: { [weak self] step in
            await self?.show(step)
        }) { feed, validators in
            try await fetcher.fetch(feed, validators: validators)
        }
        let now = Date.now
        for (job, result) in zip(jobs, results) {
            guard let index = subscriptions.firstIndex(where: { $0.feed == job.0 }) else { continue }
            switch result {
            case .success(.unchanged):
                subscriptions[index].refreshed = now
                failures[job.0.absoluteString] = nil
            case .success(.updated(let fresh, let validators)):
                subscriptions[index].apply(fresh, validators: validators, at: now)
                failures[job.0.absoluteString] = nil
            case .failure(let error):
                failures[job.0.absoluteString] = error.localizedDescription
            }
        }
        changed()
        onEpisodes?()
    }

    private func show(_ step: SyncProgress) {
        progress = step
    }

    // MARK: Listening

    func state(of uri: String) -> PlayState? { states[uri] }

    func setState(_ state: PlayState, for uri: String) {
        setState(state, for: [uri])
    }

    /// Many at once, written to disk once.
    func setState(_ state: PlayState, for uris: [String]) {
        let now = Date.now
        for uri in uris {
            remember(state, for: uri, at: now)
            cloud?.episode(uri, state: state, at: now)
        }
        saveStates()
    }

    /// States from another device; only those set later than the ones here are taken.
    func applyStates(_ incoming: [String: Stamped<PlayState>]) {
        if !loaded { early.merge(incoming) { here, there in there.updated > here.updated ? there : here } }
        if states.take(incoming) { saveStates() }
    }

    /// Before the stored states are read, a change waits beside them; saving then would replace thousands of marks with a few.
    private func remember(_ state: PlayState, for uri: String, at date: Date) {
        states.set(state, for: uri, at: date)
        if !loaded { early[uri] = Stamped(state, updated: date) }
    }

    // MARK: Storage

    private func changed() {
        subscriptions.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        rebuild()
        guard loaded else { return }
        write(subscriptions, to: subscriptionsFile)
    }

    private func saveStates() {
        guard loaded else { return }
        write(states, to: statesFile)
    }

    private func write(_ value: some Encodable & Sendable, to file: URL) {
        let folder = folder
        writer.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode(value).write(to: file, options: .atomic)
        }
    }

    private func rebuild() {
        var byPodcast: [String: [MediaItem]] = [:]
        var showOf: [String: MediaItem] = [:]
        var byURI: [String: MediaItem] = [:]
        let shows = subscriptions.map { ($0, $0.mediaItem) }
        for (subscription, show) in shows {
            let items = subscription.episodeItems
            byPodcast[show.uri] = items
            for item in items {
                showOf[item.uri] = show
                byURI[item.uri] = item
            }
        }
        podcasts = shows.map(\.1)
        episodesOfPodcast = byPodcast
        podcastOfEpisode = showOf
        episodeByURI = byURI
        allEpisodes = EpisodeFeed.all(byPodcast)
        latestEpisodes = EpisodeFeed.latest(byPodcast)
    }
}
