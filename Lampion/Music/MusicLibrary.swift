import Foundation
import Observation
import LampionKit

/// What the music tab browses: one Plex library or Spotify; one at a time, chosen at the top when there are several.
struct MusicSource: Hashable, Identifiable {
    enum Kind: String { case plex, spotify }

    let kind: Kind
    /// The Plex library's key; Spotify has only one library.
    let library: String?
    let name: String

    var id: String { library.map { "\(kind.rawValue).\($0)" } ?? kind.rawValue }

    static func == (a: MusicSource, b: MusicSource) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let spotify = MusicSource(kind: .spotify, library: nil, name: "Spotify")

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
    var tracks: [MediaItem] = []
    var playlists: [MediaItem] = []

    var isEmpty: Bool { recentlyPlayed.isEmpty && recentAlbums.isEmpty && tracks.isEmpty && playlists.isEmpty }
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
        didSet { UserDefaults.standard.set(chosen, forKey: "music.source") }
    }

    @ObservationIgnored var pagers: [String: LibraryPager] = [:]
    @ObservationIgnored private let plexLink: PlexLink
    @ObservationIgnored private let plex: PlexMusicStore
    @ObservationIgnored private let spotify: SpotifyLink

    init(plexLink: PlexLink, plex: PlexMusicStore, spotify: SpotifyLink) {
        self.plexLink = plexLink
        self.plex = plex
        self.spotify = spotify
        chosen = UserDefaults.standard.string(forKey: "music.source")
    }

    var sources: [MusicSource] {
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

    func loadHome(force: Bool = false) async {
        guard let source, force || homes[source.id] == nil, !homeLoading else { return }
        homeLoading = true
        defer { homeLoading = false }
        do {
            homes[source.id] = if let library = source.library {
                try await plexHome(library)
            } else {
                try await spotifyHome()
            }
            homeError = nil
        } catch {
            homeError = Self.message(error)
        }
    }

    private func plexHome(_ library: String) async throws -> MusicHome {
        async let played = try? plex.recentlyPlayed(in: library)
        async let added = plex.recentlyAdded(in: library)
        async let lists = try? plex.playlists(size: 20).items
        var home = MusicHome()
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
        home.recentAlbums = try await albums.items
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
        home.recentAlbums = try await albums.items
        home.playlists = await lists ?? []
        home.tracks = Array((await liked ?? []).prefix(30))
        return home
    }

    private static let likedSongs = "spotify:collection:tracks"

    // MARK: Lists

    func page(_ section: MusicSection, source: MusicSource, after cursor: String?) async throws -> LibraryPage {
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
        case (_, .home):
            return LibraryPage(items: [], next: nil)
        }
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
        let webSearch = spotify.hasWebToken && !spotify.usesBridge
        async let fromSpotify: Spotify.SearchResults? = webSearch ? try? spotify.client.search(query) : nil
        var found = await fromPlex ?? Found()
        if let result = await fromSpotify {
            found.artists += result.artists?.items ?? []
            found.albums += result.albums?.items ?? []
            found.tracks += result.tracks?.items ?? []
            found.playlists += result.playlists?.items ?? []
        }
        return found
    }

    func clear() {
        homes = [:]
        pagers = [:]
    }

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
