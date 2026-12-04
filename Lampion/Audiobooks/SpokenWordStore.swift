import SwiftUI
import LampionKit

/// Series and the podcast feed: shown from disk at once, refreshed from the server in the background.
@MainActor
@Observable
final class SpokenWordStore {
    private(set) var series: [AudiobookSeries] = []
    private(set) var seriesLoading = false
    private(set) var seriesError: String?
    /// Set while the series load; how many folders have answered.
    private(set) var seriesProgress: SyncProgress?
    /// Series the last load could not reach; they show their earlier state.
    private(set) var seriesMissing = 0
    private(set) var podcasts: [MediaItem] = []
    private(set) var podcastsError: String?
    private(set) var feedLoading = false
    /// Set while the episode lists load; how many shows have answered.
    private(set) var feedProgress: SyncProgress?
    private(set) var latestEpisodes: [MediaItem] = []
    private(set) var allEpisodes: [MediaItem] = []
    /// The podcast of each episode in the feed, by episode URI.
    private(set) var podcastOfEpisode: [String: MediaItem] = [:]
    private(set) var seriesLoaded = false
    private(set) var podcastsLoaded = false

    @ObservationIgnored private var episodes: [String: [MediaItem]] = [:]
    @ObservationIgnored private var cache: DiskCache?
    @ObservationIgnored private var seriesRefreshed: Date?
    @ObservationIgnored private var feedRefreshed: Date?
    @ObservationIgnored private var seriesTask: Task<Void, Never>?
    @ObservationIgnored private var feedTask: Task<Void, Never>?

    /// Series change rarely; the feed costs a full episode list per show, so it is not fetched on every visit.
    private let seriesFreshness: TimeInterval = 6 * 60 * 60
    private let feedFreshness: TimeInterval = 60 * 60

    /// Shows what the last visit stored for this server.
    func restore(from cache: DiskCache?) {
        seriesTask?.cancel()
        feedTask?.cancel()
        seriesTask = nil
        feedTask = nil
        self.cache = cache
        guard let cache else { reset(); return }
        series = cache.load([AudiobookSeries].self, key: "series") ?? []
        podcasts = cache.load([MediaItem].self, key: "podcasts") ?? []
        episodes = cache.load([String: [MediaItem]].self, key: "episodes") ?? [:]
        seriesLoaded = !series.isEmpty
        podcastsLoaded = !podcasts.isEmpty
        seriesRefreshed = seriesLoaded ? cache.load(Date.self, key: "series-refreshed") : nil
        feedRefreshed = episodes.isEmpty ? nil : cache.load(Date.self, key: "episodes-refreshed")
        rebuildFeed()
    }

    func reset() {
        seriesTask?.cancel()
        feedTask?.cancel()
        seriesTask = nil
        feedTask = nil
        series = []
        podcasts = []
        episodes = [:]
        seriesLoaded = false
        podcastsLoaded = false
        seriesError = nil
        seriesMissing = 0
        seriesRefreshed = nil
        feedRefreshed = nil
        rebuildFeed()
    }

    /// The load belongs to the store, so leaving the screen does not cut it off halfway.
    func loadSeries(client: MAClient?, force: Bool = false) async {
        if let seriesTask { return await seriesTask.value }
        guard let client else { return }
        guard force || seriesRefreshed.map({ Date.now.timeIntervalSince($0) > seriesFreshness }) ?? true else { return }
        let task = Task { await fetchSeries(client) }
        seriesTask = task
        await task.value
        seriesTask = nil
    }

    private func fetchSeries(_ client: MAClient) async {
        seriesLoading = true
        defer {
            seriesLoading = false
            seriesProgress = nil
        }
        do {
            let refresh = try await client.audiobookSeries(previous: series) { [weak self] step in
                await self?.showSeriesProgress(step)
            }
            guard !Task.isCancelled else { return }
            series = refresh.series
            seriesLoaded = true
            seriesError = nil
            seriesMissing = refresh.failed
            store(refresh.series, key: "series")
            // A series that did not answer is asked again on the next visit instead of hours later.
            guard refresh.isComplete else { return }
            seriesRefreshed = .now
            store(Date.now, key: "series-refreshed")
        } catch {
            seriesError = error.localizedDescription
        }
    }

    private func showSeriesProgress(_ step: SyncProgress) {
        seriesProgress = step
    }

    /// Loads the shows, then their episodes a few at a time; the feed fills in as they arrive.
    func loadPodcasts(client: MAClient?, force: Bool = false) async {
        if let feedTask { return await feedTask.value }
        guard let client else { return }
        guard force || feedRefreshed.map({ Date.now.timeIntervalSince($0) > feedFreshness }) ?? true else { return }
        let task = Task { await fetchPodcasts(client) }
        feedTask = task
        await task.value
        feedTask = nil
    }

    private func fetchPodcasts(_ client: MAClient) async {
        feedLoading = true
        defer { feedLoading = false }
        do {
            podcasts = try await client.library(.podcasts, limit: 500)
            podcastsLoaded = true
            podcastsError = nil
            store(podcasts, key: "podcasts")
        } catch {
            podcastsError = error.localizedDescription
            return
        }
        let shows = podcasts
        episodes = episodes.filter { key, _ in shows.contains { $0.uri == key } }
        var failed = 0
        var answered = 0
        feedProgress = SyncProgress(total: shows.count)
        defer { feedProgress = nil }
        await withTaskGroup(of: (String, [MediaItem]?).self) { group in
            var next = 0
            func addNext() {
                guard next < shows.count else { return }
                let show = shows[next]
                next += 1
                group.addTask { (show.uri, try? await EpisodeFeed.trimmed(client.podcastEpisodes(show))) }
            }
            for _ in 0..<6 { addNext() }
            for await (uri, fresh) in group {
                if Task.isCancelled { return }
                answered += 1
                feedProgress = SyncProgress(done: answered, total: shows.count)
                if let fresh {
                    episodes[uri] = fresh
                    rebuildFeed()
                } else {
                    failed += 1
                }
                addNext()
            }
        }
        guard !Task.isCancelled else { return }
        store(episodes, key: "episodes")
        // A show that did not answer is asked again on the next visit instead of an hour later.
        guard failed == 0 else { return }
        feedRefreshed = .now
        store(Date.now, key: "episodes-refreshed")
    }

    /// The podcast an episode belongs to; the episode's own reference when the feed does not know it.
    func podcast(of episode: MediaItem) -> MediaItem {
        if let known = podcastOfEpisode[episode.uri] { return known }
        let reference = episode.podcast
        return MediaItem(
            itemId: reference?.itemId ?? episode.itemId, provider: reference?.provider ?? episode.provider,
            name: reference?.name ?? "", uri: reference?.uri ?? episode.uri, mediaType: .podcast,
            images: reference?.image.map { [$0] } ?? []
        )
    }

    private func rebuildFeed() {
        latestEpisodes = EpisodeFeed.latest(episodes)
        allEpisodes = EpisodeFeed.all(episodes)
        var owners: [String: MediaItem] = [:]
        for show in podcasts {
            for episode in episodes[show.uri] ?? [] { owners[episode.uri] = show }
        }
        podcastOfEpisode = owners
    }

    /// Writes off the main thread; the lists can be several megabytes.
    private func store<T: Encodable & Sendable>(_ value: T, key: String) {
        guard let cache else { return }
        Task.detached(priority: .utility) { cache.save(value, key: key) }
    }
}
