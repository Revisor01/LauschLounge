import SwiftUI
import LampionKit

/// Series and the podcast feed: shown from disk at once, refreshed from the server in the background.
@MainActor
@Observable
final class SpokenWordStore {
    private(set) var series: [AudiobookSeries] = []
    private(set) var seriesLoading = false
    private(set) var seriesError: String?
    private(set) var podcasts: [MediaItem] = []
    private(set) var podcastsError: String?
    private(set) var feedLoading = false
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

    /// Series change rarely; the feed costs a full episode list per show, so it is not fetched on every visit.
    private let seriesFreshness: TimeInterval = 6 * 60 * 60
    private let feedFreshness: TimeInterval = 60 * 60

    /// Shows what the last visit stored for this server.
    func restore(from cache: DiskCache?) {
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
        series = []
        podcasts = []
        episodes = [:]
        seriesLoaded = false
        podcastsLoaded = false
        seriesRefreshed = nil
        feedRefreshed = nil
        rebuildFeed()
    }

    func loadSeries(client: MAClient?, force: Bool = false) async {
        guard let client, !seriesLoading else { return }
        guard force || seriesRefreshed.map({ Date.now.timeIntervalSince($0) > seriesFreshness }) ?? true else { return }
        seriesLoading = true
        defer { seriesLoading = false }
        do {
            let fresh = try await client.audiobookSeries()
            series = fresh
            seriesLoaded = true
            seriesError = nil
            seriesRefreshed = .now
            store(fresh, key: "series")
            store(Date.now, key: "series-refreshed")
        } catch {
            seriesError = error.localizedDescription
        }
    }

    /// Loads the shows, then their episodes a few at a time; the feed fills in as they arrive.
    func loadPodcasts(client: MAClient?, force: Bool = false) async {
        guard let client, !feedLoading else { return }
        guard force || feedRefreshed.map({ Date.now.timeIntervalSince($0) > feedFreshness }) ?? true else { return }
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
        await withTaskGroup(of: (String, [MediaItem]?).self) { group in
            var next = 0
            func addNext() {
                guard next < shows.count else { return }
                let show = shows[next]
                next += 1
                group.addTask { (show.uri, try? await EpisodeFeed.trimmed(client.podcastEpisodes(show))) }
            }
            for _ in 0..<4 { addNext() }
            for await (uri, fresh) in group {
                if let fresh {
                    episodes[uri] = fresh
                    rebuildFeed()
                }
                addNext()
            }
        }
        feedRefreshed = .now
        store(episodes, key: "episodes")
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
