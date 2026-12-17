import Foundation
import Observation
import LauschLoungeKit

/// Followed podcasts, where episodes stand and favorite stations, shared between the listener's devices through iCloud.
@MainActor
@Observable
final class CloudSync {
    /// On unless switched off; without an iCloud account the store simply stays local.
    var isEnabled: Bool {
        didSet {
            ActiveProfile.defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { start() }
        }
    }
    private(set) var lastSync: Date?

    /// Brings a state from iCloud onto this device.
    @ObservationIgnored var apply: ((CloudState) -> Void)?
    /// What this device holds, for the first sync.
    @ObservationIgnored var local: (() -> CloudState)?

    @ObservationIgnored private let store = NSUbiquitousKeyValueStore.default
    @ObservationIgnored private var pendingEpisodes: [String: Stamped<PlayState>] = [:]
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private var observer: NSObjectProtocol?

    private static let enabledKey = "cloud.sync"
    private static let feedsKey = "feeds.v1"
    private static let episodesKey = "episodes.v1"
    private static let stationsKey = "stations.v1"
    private static let bookmarksKey = "bookmarks.v1"

    /// Whether this profile may use iCloud at all.
    let allowed: Bool

    init(allowed: Bool = true) {
        self.allowed = allowed
        isEnabled = allowed && (ActiveProfile.defaults.object(forKey: Self.enabledKey) as? Bool ?? true)
    }

    /// Stops listening, so a model that was replaced takes no more changes.
    func stop() {
        flushTask?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    /// Listens for changes from other devices and merges what this device has into iCloud once.
    func start() {
        guard isEnabled else { return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: store, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.pull() }
            }
        }
        store.synchronize()
        var state = read()
        if let mine = local?(), state.merge(mine) { write(state) }
        pull()
    }

    func pull() {
        guard isEnabled else { return }
        var state = read()
        // Der Episodenstand reist als ein Wert: ein anderes Gerät kann dabei Neueres von hier ersetzt haben.
        if let mine = local?().episodes, state.mergeEpisodes(mine) { write(state) }
        apply?(state)
        lastSync = .now
    }

    // MARK: Changes on this device

    func followed(_ feed: URL, title: String) {
        record { $0.feeds[feed.absoluteString] = Stamped(title, updated: .now) }
    }

    func dropped(_ feed: URL) {
        record { $0.feeds[feed.absoluteString] = Stamped(nil, updated: .now) }
    }

    func bookmark(_ bookmark: Bookmark?, at time: Int, of uri: String) {
        record { $0.bookmarks[CloudState.bookmarkKey(uri, time: time)] = Stamped(bookmark, updated: .now) }
    }

    func station(_ station: MediaItem, isFavorite: Bool) {
        record { $0.stations[station.uri] = Stamped(isFavorite ? station : nil, updated: .now) }
    }

    /// Positions change while playing, so they go up together after a quiet moment.
    func episode(_ uri: String, state: PlayState, at date: Date) {
        guard isEnabled else { return }
        pendingEpisodes[uri] = Stamped(state, updated: date)
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Sends what waits, such as when the app goes to the background.
    func flush() {
        flushTask?.cancel()
        guard !pendingEpisodes.isEmpty else { return }
        let pending = pendingEpisodes
        pendingEpisodes = [:]
        // Inzwischen kann von einem anderen Gerät Neueres angekommen sein; das bleibt stehen.
        record { state in _ = state.mergeEpisodes(pending) }
    }

    private func record(_ change: (inout CloudState) -> Void) {
        guard isEnabled else { return }
        var state = read()
        change(&state)
        write(state)
    }

    // MARK: Store

    private func read() -> CloudState {
        var state = CloudState()
        let decoder = JSONDecoder()
        if let data = store.data(forKey: Self.feedsKey) { state.feeds = (try? decoder.decode([String: Stamped<String>].self, from: data)) ?? [:] }
        if let data = store.data(forKey: Self.episodesKey) { state.episodes = (try? decoder.decode([String: Stamped<PlayState>].self, from: data)) ?? [:] }
        if let data = store.data(forKey: Self.stationsKey) { state.stations = (try? decoder.decode([String: Stamped<MediaItem>].self, from: data)) ?? [:] }
        if let data = store.data(forKey: Self.bookmarksKey) { state.bookmarks = (try? decoder.decode([String: Stamped<Bookmark>].self, from: data)) ?? [:] }
        return state
    }

    private func write(_ state: CloudState) {
        var state = state
        state.trim()
        let encoder = JSONEncoder()
        let current = read()
        if state.feeds != current.feeds, let data = try? encoder.encode(state.feeds) { store.set(data, forKey: Self.feedsKey) }
        if state.episodes != current.episodes, let data = try? encoder.encode(state.episodes) { store.set(data, forKey: Self.episodesKey) }
        if state.stations != current.stations, let data = try? encoder.encode(state.stations) { store.set(data, forKey: Self.stationsKey) }
        if state.bookmarks != current.bookmarks, let data = try? encoder.encode(state.bookmarks) { store.set(data, forKey: Self.bookmarksKey) }
    }
}
