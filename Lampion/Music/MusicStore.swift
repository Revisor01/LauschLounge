import SwiftUI
import LampionKit

/// The shelves of the music start screen.
struct MusicHome: Equatable, Codable {
    var recentlyPlayed: [MediaItem] = []
    var recentAlbums: [MediaItem] = []
    var recentTracks: [MediaItem] = []
    var favorites: [MediaItem] = []
    var picks: [MediaItem] = []
    var playlists: [MediaItem] = []

    var isEmpty: Bool {
        recentlyPlayed.isEmpty && recentAlbums.isEmpty && recentTracks.isEmpty && favorites.isEmpty && picks.isEmpty && playlists.isEmpty
    }
}

/// State of the music area that outlives tab switches: sources, the source filter, shelves, favorite marks.
@MainActor
@Observable
final class MusicStore {
    private(set) var sources: [ProviderInstance] = []
    private(set) var home: MusicHome?
    private(set) var homeLoading = false
    private(set) var favoriteMarks: [String: Bool] = [:]
    private(set) var added: Set<String> = []
    /// The instance the library is narrowed to; nil shows every music source.
    var selectedSource: String?
    private var sourcesLoaded = false
    private var homeScope: [String]?
    private var server: String?
    @ObservationIgnored private var cache: DiskCache?
    /// Shelves shown from disk until the server's fresh ones arrive.
    @ObservationIgnored private var homeIsStored = false

    /// Shows the shelves stored for this server; the first load replaces them.
    func restore(from cache: DiskCache?) {
        self.cache = cache
        server = nil
        sourcesLoaded = false
        sources = cache?.load([ProviderInstance].self, key: "music-sources") ?? []
        home = cache?.load(MusicHome.self, key: "music-home")
        homeIsStored = home != nil
        homeScope = nil
        selectedSource = nil
    }

    /// Provider instances a library request is limited to.
    var scope: [String] {
        if let selectedSource { return [selectedSource] }
        return sources.map(\.instanceId)
    }

    var selectedSourceName: String? {
        sources.first { $0.instanceId == selectedSource }?.name
    }

    /// Loads the music sources once per connection.
    func loadSources(client: MAClient?, server: String?) async {
        if self.server == nil, homeIsStored || !sources.isEmpty {
            self.server = server
        } else if server != self.server {
            reset(for: server)
        }
        guard let client, !sourcesLoaded else { return }
        guard let all = try? await client.providers() else { return }
        sources = all.musicSources
        sourcesLoaded = true
        save(sources, key: "music-sources")
        if let selectedSource, !sources.contains(where: { $0.instanceId == selectedSource }) { self.selectedSource = nil }
    }

    func loadHome(client: MAClient?, server: String?, force: Bool = false) async {
        guard let client, !homeLoading else { return }
        await loadSources(client: client, server: server)
        let scope = scope
        guard force || home == nil || homeScope != scope else { return }
        homeLoading = true
        defer { homeLoading = false }
        async let played = try? client.recentlyPlayed(limit: 20, types: [.album, .playlist, .artist, .track])
        async let albums = try? client.library(.albums, providers: scope, order: .recentlyAdded, limit: 20)
        async let tracks = try? client.library(.tracks, providers: scope, order: .recentlyAdded, limit: 20)
        async let picks = try? client.library(.albums, providers: scope, order: .random, limit: 12)
        async let playlists = try? client.library(.playlists, providers: scope, order: .recentlyAdded, limit: 20)
        async let favoriteArtists = try? client.library(.artists, favoritesOnly: true, providers: scope, limit: 12)
        async let favoriteAlbums = try? client.library(.albums, favoritesOnly: true, providers: scope, limit: 12)
        async let favoritePlaylists = try? client.library(.playlists, favoritesOnly: true, providers: scope, limit: 12)
        async let favoriteTracks = try? client.library(.tracks, favoritesOnly: true, providers: scope, limit: 12)
        var loaded = MusicHome()
        loaded.recentlyPlayed = (await played ?? []).musicOnly
        loaded.recentAlbums = (await albums ?? []).musicOnly
        loaded.recentTracks = (await tracks ?? []).musicOnly
        loaded.picks = (await picks ?? []).musicOnly
        loaded.playlists = (await playlists ?? []).musicOnly
        let favorites = [await favoriteArtists, await favoriteAlbums, await favoritePlaylists, await favoriteTracks]
        loaded.favorites = favorites.flatMap { $0 ?? [] }.musicOnly
        home = loaded
        homeScope = scope
        homeIsStored = false
        if selectedSource == nil { save(loaded, key: "music-home") }
    }

    private func save<T: Encodable & Sendable>(_ value: T, key: String) {
        guard let cache else { return }
        Task.detached(priority: .utility) { cache.save(value, key: key) }
    }

    /// Another server has other sources and another library.
    private func reset(for server: String?) {
        self.server = server
        sources = []
        sourcesLoaded = false
        home = nil
        homeScope = nil
        favoriteMarks = [:]
        added = []
        selectedSource = nil
    }

    /// The favorite state as last set here, otherwise as the server sent it.
    func isFavorite(_ item: MediaItem) -> Bool {
        favoriteMarks[item.uri] ?? (item.favorite == true)
    }

    func markFavorite(_ item: MediaItem, _ favorite: Bool) {
        favoriteMarks[item.uri] = favorite
    }

    func isInLibrary(_ item: MediaItem) -> Bool {
        item.isInLibrary || added.contains(item.uri)
    }

    func markAdded(_ item: MediaItem) {
        added.insert(item.uri)
    }

    /// The configured name of a source, such as the name of a Plex library.
    func name(of source: MediaSource) -> String {
        if source.kind == .local { return String(localized: "Local files") }
        return source.name
    }
}
