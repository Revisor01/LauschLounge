import Foundation
import Observation
import LauschLoungeKit

/// What the music tab browses: everything together or one library; chosen at the top when there are several.
struct MusicSource: Hashable, Identifiable {
    enum Kind: String { case all, plex, subsonic, jellyfin }

    let kind: Kind
    /// The library's key on its server.
    let library: String?
    let name: String

    var id: String { library.map { "\(kind.rawValue).\($0)" } ?? kind.rawValue }

    static func == (a: MusicSource, b: MusicSource) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let all = MusicSource(kind: .all, library: nil, name: String(localized: "All Sources"))

    static func plex(_ library: Plex.Section) -> MusicSource {
        MusicSource(kind: .plex, library: library.key, name: library.title.isEmpty ? "Plex" : library.title)
    }

    static func subsonic(named name: String) -> MusicSource {
        MusicSource(kind: .subsonic, library: nil, name: name)
    }

    static let jellyfin = MusicSource(kind: .jellyfin, library: nil, name: "Jellyfin")
}

/// The parts of the music tab.
enum MusicSection: String, Hashable, CaseIterable {
    case home, albums, artists, playlists
}

/// The shelves of the music start screen.
struct MusicHome: Equatable, Codable {
    var recentlyPlayed: [MediaItem] = []
    var recentAlbums: [MediaItem] = []
    /// Albums the listener keeps, where the server has such a list.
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

/// The music servers behind one set of questions: shelves, lists, tracks of an album, an artist's albums, search.
@MainActor
@Observable
final class MusicLibrary {
    private(set) var homes: [String: MusicHome] = [:]
    private(set) var homeError: String?
    private(set) var homeLoading = false

    /// The id of the source picked at the top.
    var chosen: String? {
        didSet { ActiveProfile.defaults.set(chosen, forKey: "music.shown") }
    }

    @ObservationIgnored var pagers: [String: LibraryPager] = [:]
    /// Shelves and lists as last loaded, so the tab fills at once after a restart.
    @ObservationIgnored let cache: DiskCache
    @ObservationIgnored private var homeRefreshed: [String: Date] = [:]
    private let freshness: TimeInterval = 15 * 60
    @ObservationIgnored private let plexLink: PlexLink
    @ObservationIgnored private let plex: PlexMusicStore
    @ObservationIgnored private let subsonic: SubsonicLink
    @ObservationIgnored private let jellyfin: JellyfinLink
    /// The server sends all artists at once; the list pages through this copy.
    @ObservationIgnored private var subsonicArtists: [MediaItem] = []

    init(plexLink: PlexLink, plex: PlexMusicStore, subsonic: SubsonicLink, jellyfin: JellyfinLink) {
        self.plexLink = plexLink
        self.plex = plex
        self.subsonic = subsonic
        self.jellyfin = jellyfin
        chosen = ActiveProfile.defaults.string(forKey: "music.shown")
        let base = ActiveProfile.caches
        cache = DiskCache(directory: base.appending(path: "\(DataFolder.name)/Music", directoryHint: .isDirectory))
        homes = cache.load([String: MusicHome].self, key: "homes") ?? [:]
    }

    /// Every connected library, then all of them together in front when there are several.
    var sources: [MusicSource] {
        let real = connected
        return real.count > 1 ? [.all] + real : real
    }

    private var connected: [MusicSource] {
        let plexSources = plexLink.isSignedIn ? plex.enabled.map(MusicSource.plex) : []
        return plexSources + (subsonic.isConnected ? [.subsonic(named: subsonic.displayName)] : []) + (jellyfin.isConnected ? [.jellyfin] : [])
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
        case .subsonic: try await subsonicHome()
        case .jellyfin: try await jellyfinHome()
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
        // What several servers have shows once, naming each.
        home.recentlyPlayed = SourceMerge.combined(Self.sequenced(loaded.map(\.recentlyPlayed)))
        home.recentAlbums = SourceMerge.combined(Self.sequenced(loaded.map(\.recentAlbums)))
        home.savedAlbums = SourceMerge.combined(loaded.flatMap(\.savedAlbums))
        home.tracks = SourceMerge.combined(loaded.flatMap(\.tracks))
        home.playlists = Self.sequenced(loaded.map(\.playlists))
        home.mostPlayed = SourceMerge.combined(Self.sequenced(loaded.map(\.mostPlayed)))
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

    private func subsonicHome() async throws -> MusicHome {
        let client = try subsonic.requireClient()
        async let played = try? client.albums(.recent, size: 20).items
        async let added = client.albums(.newest, size: 20).items
        async let starred = try? client.starred()
        async let lists = try? client.playlists()
        async let most = try? client.albums(.frequent, size: 20).items
        var home = MusicHome()
        home.recentAlbums = try await added
        home.recentlyPlayed = await played ?? []
        let kept = await starred
        home.savedAlbums = kept?.albums ?? []
        home.tracks = kept?.tracks ?? []
        home.playlists = await lists ?? []
        home.mostPlayed = await most ?? []
        return home
    }

    private func jellyfinHome() async throws -> MusicHome {
        let client = try jellyfin.requireClient()
        async let played = try? client.albums(.recent, limit: 20).items
        async let added = client.albums(.newest, limit: 20).items
        async let hearts = try? client.favorites()
        async let lists = try? client.playlists()
        async let most = try? client.albums(.frequent, limit: 20).items
        var home = MusicHome()
        home.recentAlbums = try await added
        home.recentlyPlayed = await played ?? []
        let kept = await hearts
        home.savedAlbums = kept?.albums ?? []
        home.tracks = kept?.tracks ?? []
        home.playlists = await lists ?? []
        home.mostPlayed = await most ?? []
        return home
    }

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
        case (.subsonic, .albums):
            let page = try await subsonic.requireClient().albums(.title, size: 60, offset: offset)
            return LibraryPage(items: page.items, next: page.nextOffset.map(String.init))
        case (.subsonic, .artists):
            if offset == 0 { subsonicArtists = try await subsonic.requireClient().artists() }
            let end = min(offset + 100, subsonicArtists.count)
            let items = offset < end ? Array(subsonicArtists[offset..<end]) : []
            return LibraryPage(items: items, next: end < subsonicArtists.count ? String(end) : nil)
        case (.subsonic, .playlists):
            return LibraryPage(items: offset == 0 ? try await subsonic.requireClient().playlists() : [], next: nil)
        case (.jellyfin, .albums):
            let page = try await jellyfin.requireClient().albums(.title, start: offset)
            return LibraryPage(items: page.items, next: page.nextOffset.map(String.init))
        case (.jellyfin, .artists):
            let page = try await jellyfin.requireClient().artists(start: offset)
            return LibraryPage(items: page.items, next: page.nextOffset.map(String.init))
        case (.jellyfin, .playlists):
            return LibraryPage(items: offset == 0 ? try await jellyfin.requireClient().playlists() : [], next: nil)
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

    // MARK: Inside a collection

    /// The tracks of an album or playlist; for an artist the most played ones where the source knows them.
    func tracks(of collection: MediaItem) async throws -> [MediaItem] {
        switch collection.provider {
        case "plex": return try await plex.tracks(of: collection)
        case Jellyfin.provider:
            let client = try jellyfin.requireClient()
            switch collection.mediaType {
            case .album: return try await client.tracks(album: collection.itemId)
            case .playlist: return try await client.tracks(playlist: collection.itemId)
            case .artist: return try await client.topTracks(artist: collection.itemId)
            default: return []
            }
        case Subsonic.provider:
            let client = try subsonic.requireClient()
            switch collection.mediaType {
            case .album: return try await client.tracks(album: collection.itemId)
            case .playlist: return try await client.tracks(playlist: collection.itemId)
            case .artist: return try await client.topTracks(artist: collection.name)
            default: return []
            }
        default: return []
        }
    }

    func albums(of artist: MediaItem) async throws -> [MediaItem] {
        switch artist.provider {
        case "plex": return try await plex.albums(of: artist)
        case Subsonic.provider: return try await subsonic.requireClient().albums(artist: artist.itemId)
        case Jellyfin.provider: return try await jellyfin.requireClient().albums(artist: artist.itemId)
        default: return []
        }
    }

    // MARK: Search

    struct Found {
        var artists: [MediaItem] = []
        var albums: [MediaItem] = []
        var tracks: [MediaItem] = []
        var playlists: [MediaItem] = []

        var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty }
    }

    /// Searches every connected music source, or one kind of them; with several words also for the longest, keeping what holds them all.
    func search(_ query: String, in kind: MusicSource.Kind = .all) async -> Found {
        let words = SearchQuery(query)
        guard let word = words.serverWord else { return await searchSources(query, kind) }
        async let whole = searchSources(query, kind)
        async let wider = searchSources(word, kind)
        var found = await whole
        let more = await wider
        found.artists.appendNew(words.filter(more.artists))
        found.albums.appendNew(words.filter(more.albums))
        found.tracks.appendNew(words.filter(more.tracks))
        found.playlists.appendNew(words.filter(more.playlists))
        found.artists = SourceMerge.combined(found.artists)
        found.albums = SourceMerge.combined(found.albums)
        found.tracks = SourceMerge.combined(found.tracks)
        return found
    }

    /// One that fails leaves the others standing; what several have shows once, naming each.
    private func searchSources(_ query: String, _ kind: MusicSource.Kind) async -> Found {
        let any = kind == .all
        async let fromPlex: Found? = plexLink.isSignedIn && (any || kind == .plex) ? try? plex.search(query) : nil
        async let fromSubsonic = any || kind == .subsonic ? try? subsonic.client?.search(query) : nil
        async let fromJellyfin = any || kind == .jellyfin ? try? jellyfin.client?.search(query) : nil
        var found = await fromPlex ?? Found()
        if let other = await fromSubsonic {
            found.artists += other.artists
            found.albums += other.albums
            found.tracks += other.tracks
        }
        if let other = await fromJellyfin {
            found.artists += other.artists
            found.albums += other.albums
            found.tracks += other.tracks
        }
        found.artists = SourceMerge.combined(found.artists)
        found.albums = SourceMerge.combined(found.albums)
        found.tracks = SourceMerge.combined(found.tracks)
        return found
    }

    func clear() {
        homes = [:]
        pagers = [:]
        homeRefreshed = [:]
        subsonicArtists = []
        cache.clear()
    }

    var cacheSize: Int64 { cache.size }

    static func message(_ error: Error) -> String {
        error.localizedDescription
    }
}

extension Array where Element == MediaItem {
    mutating func appendNew(_ items: [MediaItem]) {
        var known = Set(map(\.uri))
        for item in items where known.insert(item.uri).inserted { append(item) }
    }
}
