import Foundation
import Observation
import LampionKit

/// What the music tab browses: everything together, one Plex library or Spotify; chosen at the top when there are several.
struct MusicSource: Hashable, Identifiable {
    enum Kind: String { case all, plex, spotify }

    let kind: Kind
    /// The Plex library's key; Spotify has only one library.
    let library: String?
    let name: String

    var id: String { library.map { "\(kind.rawValue).\($0)" } ?? kind.rawValue }

    static func == (a: MusicSource, b: MusicSource) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let spotify = MusicSource(kind: .spotify, library: nil, name: "Spotify")
    static let all = MusicSource(kind: .all, library: nil, name: String(localized: "All Sources"))

    static func plex(_ library: Plex.Section) -> MusicSource {
        MusicSource(kind: .plex, library: library.key, name: library.title.isEmpty ? "Plex" : library.title)
    }
}

/// The parts of the music tab.
enum MusicSection: String, Hashable, CaseIterable {
    case home, albums, artists, playlists
}

/// The shelves of the music start screen.
struct MusicHome: Equatable, Codable {
    var recentlyPlayed: [MediaItem] = []
    var recentAlbums: [MediaItem] = []
    /// Albums saved in Spotify; Plex has no such list.
    var savedAlbums: [MediaItem] = []
    var tracks: [MediaItem] = []
    var playlists: [MediaItem] = []
    /// Albums played most often, as the server counts across all players.
    var mostPlayed: [MediaItem] = []

    var isEmpty: Bool { recentlyPlayed.isEmpty && recentAlbums.isEmpty && savedAlbums.isEmpty && tracks.isEmpty && playlists.isEmpty && mostPlayed.isEmpty }
}

/// One page of a list, with what to ask for the next.
struct LibraryPage {
    let items: [MediaItem]
    let next: String?
}

/// Plex and Spotify behind one set of questions: shelves, lists, tracks of an album, an artist's albums, search.
@MainActor
@Observable
final class MusicLibrary {
    private(set) var homes: [String: MusicHome] = [:]
    private(set) var homeError: String?
    private(set) var homeLoading = false

    /// The id of the source picked at the top.
    var chosen: String? {
        didSet { UserDefaults.standard.set(chosen, forKey: "music.shown") }
    }

    @ObservationIgnored var pagers: [String: LibraryPager] = [:]
    /// Shelves and lists as last loaded, so the tab fills at once after a restart.
    @ObservationIgnored let cache: DiskCache
    @ObservationIgnored private var homeRefreshed: [String: Date] = [:]
    private let freshness: TimeInterval = 15 * 60
    @ObservationIgnored private let plexLink: PlexLink
    @ObservationIgnored private let plex: PlexMusicStore
    @ObservationIgnored private let spotify: SpotifyLink

    init(plexLink: PlexLink, plex: PlexMusicStore, spotify: SpotifyLink) {
        self.plexLink = plexLink
        self.plex = plex
        self.spotify = spotify
        chosen = UserDefaults.standard.string(forKey: "music.shown")
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = DiskCache(directory: base.appending(path: "Lampion/Music", directoryHint: .isDirectory))
        homes = cache.load([String: MusicHome].self, key: "homes") ?? [:]
    }

    /// Every connected library, then all of them together in front when there are several.
    var sources: [MusicSource] {
        let real = connected
        return real.count > 1 ? [.all] + real : real
    }

    private var connected: [MusicSource] {
        var all = plexLink.isSignedIn ? plex.enabled.map(MusicSource.plex) : []
        if spotify.isSignedIn { all.append(.spotify) }
        return all
    }

    /// The source shown: the chosen one while it is connected, else the first connected.
    var source: MusicSource? {
        let all = sources
        if let chosen, let found = all.first(where: { $0.id == chosen }) { return found }
        return all.first
    }

    var home: MusicHome? { source.flatMap { homes[$0.id] } }

    // MARK: Start screen

    /// Shows the stored shelves and asks the server again only when they are older than the freshness or on pull.
    func loadHome(force: Bool = false) async {
        guard let source, !homeLoading else { return }
        let fresh = homeRefreshed[source.id].map { Date.now.timeIntervalSince($0) < freshness } ?? false
        guard force || !fresh else { return }
        homeLoading = true
        defer { homeLoading = false }
        do {
            let loaded = try await home(of: source)
            if homes[source.id] != loaded { homes[source.id] = loaded }
            homeRefreshed[source.id] = .now
            homeError = nil
            cache.save(homes, key: "homes")
        } catch {
            homeError = Self.message(error)
        }
    }

    private func home(of source: MusicSource) async throws -> MusicHome {
        switch source.kind {
        case .plex: try await plexHome(source.library ?? "")
        case .spotify: try await spotifyHome()
        case .all: try await combinedHome()
        }
    }

    /// The shelves of every source side by side; a source that fails leaves the others standing.
    private func combinedHome() async throws -> MusicHome {
        let parts = connected
        let tasks = parts.map { part in Task { try await self.home(of: part) } }
        var loaded: [MusicHome] = []
        var firstError: Error?
        for (part, task) in zip(parts, tasks) {
            do {
                let home = try await task.value
                loaded.append(home)
                if homes[part.id] != home { homes[part.id] = home }
                homeRefreshed[part.id] = .now
            } catch {
                firstError = firstError ?? error
            }
        }
        if loaded.isEmpty, let firstError { throw firstError }
        var home = MusicHome()
        home.recentlyPlayed = Self.sequenced(loaded.map(\.recentlyPlayed))
        home.recentAlbums = Self.sequenced(loaded.map(\.recentAlbums))
        home.savedAlbums = loaded.flatMap(\.savedAlbums)
        home.tracks = loaded.flatMap(\.tracks)
        home.playlists = Self.sequenced(loaded.map(\.playlists))
        home.mostPlayed = Self.sequenced(loaded.map(\.mostPlayed))
        return home
    }

    static func sequenced(_ lists: [[MediaItem]]) -> [MediaItem] { lists.sequenced }

    private func plexHome(_ library: String) async throws -> MusicHome {
        async let played = try? plex.recentlyPlayed(in: library)
        async let added = plex.recentlyAdded(in: library)
        async let lists = try? plex.playlists(size: 20).items
        async let most = try? plex.albums(in: library, sort: .mostPlayed, size: 20).items
        var home = MusicHome()
        home.mostPlayed = (await most ?? []).filter { ($0.details.plays ?? 0) > 0 }
        home.recentAlbums = try await added
        home.recentlyPlayed = await played ?? []
        home.playlists = await lists ?? []
        return home
    }

    private func spotifyHome() async throws -> MusicHome {
        if let bridge = spotify.bridge { return try await bridgeHome(bridge) }
        let client = spotify.client
        async let played = try? client.recentlyPlayed(limit: 30).items
        async let albums = client.savedAlbums(limit: 20)
        async let liked = try? client.savedTracks(limit: 30).items
        async let lists = try? client.playlists(limit: 20).items
        var home = MusicHome()
        home.savedAlbums = try await albums.items
        home.recentlyPlayed = (await played ?? []).uniqued
        home.tracks = await liked ?? []
        home.playlists = await lists ?? []
        return home
    }

    /// The bridge knows no history; the start screen shows the saved albums, the playlists and the liked songs.
    private func bridgeHome(_ bridge: SpotifyBridge) async throws -> MusicHome {
        async let albums = bridge.library(.albums, limit: 20)
        async let lists = try? bridge.library(.playlists, limit: 20).items
        async let liked = try? bridge.tracks(of: Self.likedSongs)
        var home = MusicHome()
        home.savedAlbums = try await albums.items
        home.playlists = await lists ?? []
        home.tracks = Array((await liked ?? []).prefix(30))
        return home
    }

    private static let likedSongs = "spotify:collection:tracks"

    // MARK: Lists

    func page(_ section: MusicSection, source: MusicSource, after cursor: String?) async throws -> LibraryPage {
        if source.kind == .all { return try await combinedPage(section, after: cursor) }
        let offset = cursor.flatMap(Int.init) ?? 0
        switch (source.kind, section) {
        case (.plex, .albums):
            let page = try await plex.albums(in: source.library ?? "", start: offset)
            return LibraryPage(items: page.items, next: page.hasMore ? String(page.nextOffset) : nil)
        case (.plex, .artists):
            let page = try await plex.artists(in: source.library ?? "", start: offset)
            return LibraryPage(items: page.items, next: page.hasMore ? String(page.nextOffset) : nil)
        case (.plex, .playlists):
            let page = try await plex.playlists(start: offset)
            return LibraryPage(items: page.items, next: page.hasMore ? String(page.nextOffset) : nil)
        case (.spotify, .albums) where spotify.usesBridge,
             (.spotify, .playlists) where spotify.usesBridge,
             (.spotify, .artists) where spotify.usesBridge:
            guard let bridge = spotify.bridge else { return LibraryPage(items: [], next: nil) }
            let library: SpotifyBridge.Library = section == .albums ? .albums : section == .playlists ? .playlists : .artists
            let page = try await bridge.library(library, offset: offset)
            return LibraryPage(items: page.items, next: page.hasMore ? String(page.nextOffset) : nil)
        case (.spotify, .albums):
            return Self.offsetPage(try await spotify.client.savedAlbums(offset: offset), from: offset)
        case (.spotify, .playlists):
            return Self.offsetPage(try await spotify.client.playlists(offset: offset), from: offset)
        case (.spotify, .artists):
            let page = try await spotify.client.followedArtists(after: cursor)
            return LibraryPage(items: page.items, next: page.hasMore ? page.cursor : nil)
        case (_, .home), (.all, _):
            return LibraryPage(items: [], next: nil)
        }
    }

    /// The sources one after another; the cursor says which source and where in it. Plex playlists belong to the server, so they come once.
    private func combinedPage(_ section: MusicSection, after cursor: String?) async throws -> LibraryPage {
        var parts = connected
        if section == .playlists, let firstPlex = parts.firstIndex(where: { $0.kind == .plex }) {
            parts = parts.enumerated().filter { $0.offset == firstPlex || $0.element.kind != .plex }.map(\.element)
        }
        let split = cursor?.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let index = split.flatMap { Int($0[0]) } ?? 0
        let inner = split.flatMap { $0.count > 1 && !$0[1].isEmpty ? String($0[1]) : nil }
        guard parts.indices.contains(index) else { return LibraryPage(items: [], next: nil) }
        let page = try await self.page(section, source: parts[index], after: inner)
        let next = page.next.map { "\(index):\($0)" } ?? (index + 1 < parts.count ? "\(index + 1):" : nil)
        return LibraryPage(items: page.items, next: next)
    }

    private static func offsetPage(_ page: Spotify.Page, from offset: Int) -> LibraryPage {
        LibraryPage(items: page.items, next: page.hasMore ? String(offset + (page.limit ?? page.items.count)) : nil)
    }

    // MARK: Inside a collection

    /// The tracks of an album or playlist; for an artist the most played ones where the source knows them.
    func tracks(of collection: MediaItem) async throws -> [MediaItem] {
        switch collection.provider {
        case "plex": return try await plex.tracks(of: collection)
        case Spotify.provider:
            if let bridge = spotify.bridge {
                let tracks = try await bridge.tracks(of: collection.uri)
                return collection.mediaType == .artist ? Array(tracks.prefix(20)) : tracks
            }
            switch collection.mediaType {
            case .album: return try await all { try await self.spotify.client.albumTracks(album: collection, offset: $0) }
            case .playlist: return try await all { try await self.spotify.client.playlistItems(playlistId: collection.itemId, offset: $0) }
            default: return []
            }
        default: return []
        }
    }

    func albums(of artist: MediaItem) async throws -> [MediaItem] {
        switch artist.provider {
        case "plex": return try await plex.albums(of: artist)
        case Spotify.provider where spotify.usesBridge: return []
        case Spotify.provider: return try await all { try await self.spotify.client.artistAlbums(artistId: artist.itemId, offset: $0) }
        default: return []
        }
    }

    /// The same artist on Spotify, found by name, when Spotify is connected.
    func spotifyArtist(named name: String) async -> MediaItem? {
        if let bridge = spotify.bridge {
            return MusicMatch.artist(named: name, among: (try? await bridge.search(name))?.artists ?? [])
        }
        guard spotify.hasWebToken else { return nil }
        let found = try? await spotify.client.search(name, types: [.artist], limit: 10)
        return MusicMatch.artist(named: name, among: found?.artists?.items ?? [])
    }

    /// Albums of a Spotify artist; the bridge lists none per artist, so a name search stands in.
    func spotifyAlbums(of artist: MediaItem) async -> [MediaItem] {
        if let bridge = spotify.bridge {
            return MusicMatch.albums(by: artist.name, among: (try? await bridge.search(artist.name, limit: 30))?.albums ?? [])
        }
        return (try? await albums(of: artist)) ?? []
    }

    /// Spotify lists in pages of 50; a long playlist needs several, but not without end.
    private func all(_ load: @escaping (Int) async throws -> Spotify.Page) async throws -> [MediaItem] {
        var items: [MediaItem] = []
        var offset = 0
        for _ in 0..<20 {
            let page = try await load(offset)
            items += page.items
            guard page.hasMore, !page.items.isEmpty else { break }
            offset += page.limit ?? page.items.count
        }
        return items
    }

    // MARK: Search

    struct Found {
        var artists: [MediaItem] = []
        var albums: [MediaItem] = []
        var tracks: [MediaItem] = []
        var playlists: [MediaItem] = []

        var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty }
    }

    /// Searches every connected music source; one that fails leaves the others standing.
    func search(_ query: String) async -> Found {
        async let fromPlex: Found? = plexLink.isSignedIn ? try? plex.search(query) : nil
        let bridge = MusicSetting.showsSpotify ? spotify.bridge : nil
        let webSearch = MusicSetting.showsSpotify && spotify.hasWebToken && bridge == nil
        async let fromSpotify: Spotify.SearchResults? = webSearch ? try? spotify.client.search(query) : nil
        async let fromBridge: SpotifyBridge.SearchResults? = bridge != nil ? try? bridge!.search(query) : nil
        var found = await fromPlex ?? Found()
        if let result = await fromSpotify {
            found.artists = Self.sequenced([found.artists, result.artists?.items ?? []])
            found.albums = Self.sequenced([found.albums, result.albums?.items ?? []])
            found.tracks = Self.sequenced([found.tracks, result.tracks?.items ?? []])
            found.playlists = Self.sequenced([found.playlists, result.playlists?.items ?? []])
        }
        if let result = await fromBridge {
            found.artists = Self.sequenced([found.artists, result.artists])
            found.albums = Self.sequenced([found.albums, result.albums])
            found.tracks = Self.sequenced([found.tracks, result.tracks])
            found.playlists = Self.sequenced([found.playlists, result.playlists])
        }
        return found
    }

    func clear() {
        homes = [:]
        pagers = [:]
        homeRefreshed = [:]
        cache.clear()
    }

    var cacheSize: Int64 { cache.size }

    static func message(_ error: Error) -> String {
        error is SpotifyError || error is SpotifyBridgeError ? SpotifyLink.message(for: error) : error.localizedDescription
    }
}

private extension Array where Element == MediaItem {
    /// Recently played lists a track once per play; the shelf shows it once.
    var uniqued: [MediaItem] {
        var seen = Set<String>()
        return filter { seen.insert($0.uri).inserted }
    }
}
