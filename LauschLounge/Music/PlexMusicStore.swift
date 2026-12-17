import Foundation
import Observation
import LauschLoungeKit

/// Browsing and playing the Plex music libraries; the listener picks which of the server's libraries show up.
@MainActor
@Observable
final class PlexMusicStore {
    /// Every music library of the server, kept on disk so the tab knows them before the server answers.
    private(set) var libraries: [Plex.Section]
    /// What each library is for; a library the server adds later counts as music.
    private(set) var uses: [String: LibraryUse]
    private(set) var librariesError: String?

    @ObservationIgnored private let link: PlexLink
    /// Where an artist was seen, so its albums are asked for in the right library.
    @ObservationIgnored private var artistLibrary: [String: String] = [:]
    @ObservationIgnored private var tagsSeen: [String: [Plex.Tag]] = [:]

    private static let librariesKey = "plex.libraries"
    private static let hiddenKey = "plex.libraries.hidden"
    private static let booksKey = "plex.libraries.books"
    private static let usesKey = "plex.libraries.use"

    init(link: PlexLink) {
        self.link = link
        libraries = ActiveProfile.defaults.data(forKey: Self.librariesKey)
            .flatMap { try? JSONDecoder().decode([Plex.Section].self, from: $0) } ?? []
        let defaults = ActiveProfile.defaults
        uses = defaults.data(forKey: Self.usesKey).flatMap { try? JSONDecoder().decode([String: LibraryUse].self, from: $0) }
            ?? LibraryUse.migrated(hidden: Set(defaults.stringArray(forKey: Self.hiddenKey) ?? []), audiobooks: defaults.string(forKey: Self.booksKey))
    }

    /// The libraries shown in the music tab, in the server's order.
    var enabled: [Plex.Section] { libraries.filter { use(of: $0) == .music } }

    /// Every library not holding audiobooks.
    var musicLibraries: [Plex.Section] { libraries.filter { use(of: $0) != .audiobooks } }

    /// The libraries whose albums fill the audiobook shelf.
    var bookLibraries: [String] { libraries.filter { use(of: $0) == .audiobooks }.map(\.key) }

    func use(of library: Plex.Section) -> LibraryUse { uses[library.key] ?? .music }

    func setUse(_ use: LibraryUse, for library: Plex.Section) {
        uses[library.key] = use
        ActiveProfile.defaults.set(try? JSONEncoder().encode(uses), forKey: Self.usesKey)
    }

    func loadLibraries() async {
        guard link.isSignedIn else { return }
        do {
            let found = try await link.musicClient().sections()
            libraries = found
            librariesError = found.isEmpty ? String(localized: "This Plex server has no music library.") : nil
            ActiveProfile.defaults.set(try? JSONEncoder().encode(found), forKey: Self.librariesKey)
        } catch {
            librariesError = error.localizedDescription
        }
    }

    func imageURL(path: String, size: Int) -> URL? {
        link.musicClientNow?.imageURL(path: path, size: max(size, 200))
    }

    func source(of item: MediaItem) async throws -> PlaybackSource {
        let client = try await link.musicClient()
        guard let url = client.streamURL(for: item) else { throw MediaError.unavailable }
        return PlaybackSource(url: url)
    }

    func similarTracks(to item: MediaItem) async throws -> [MediaItem] {
        try await link.musicClient().similarTracks(to: item)
    }

    /// The moods or genres across the shown libraries, each name once.
    func tags(_ kind: Plex.TagKind) async -> [String] {
        var names: [String] = []
        for library in enabled {
            for tag in await tags(kind, in: library.key) where !names.contains(tag.title) { names.append(tag.title) }
        }
        return names.sorted()
    }

    /// Tracks with any of the moods from every shown library; a library without the genre is left out.
    func tracks(moods: [String], genre: String?, limit: Int) async -> [MediaItem] {
        guard let client = try? await link.musicClient() else { return [] }
        let wanted = Set(moods.map { $0.lowercased() })
        var found: [MediaItem] = []
        for library in enabled {
            let keys = await tags(.mood, in: library.key).filter { wanted.contains($0.title.lowercased()) }.map(\.key)
            guard !keys.isEmpty else { continue }
            var genreKey: String?
            if let genre {
                genreKey = await tags(.genre, in: library.key).first { $0.title.lowercased() == genre.lowercased() }?.key
                if genreKey == nil { continue }
            }
            found += (try? await client.tracks(section: library.key, moods: keys, genre: genreKey, size: limit)) ?? []
        }
        return found
    }

    /// The path is asked for library by library; the first that finds one wins.
    func sonicPath(from start: MediaItem, to end: MediaItem) async -> [MediaItem] {
        guard let client = try? await link.musicClient() else { return [] }
        for library in enabled {
            if let path = try? await client.sonicPath(section: library.key, from: start.itemId, to: end.itemId), !path.isEmpty { return path }
        }
        return []
    }

    private func tags(_ kind: Plex.TagKind, in section: String) async -> [Plex.Tag] {
        let key = "\(section)|\(kind.rawValue)"
        if let known = tagsSeen[key] { return known }
        guard let found = try? await link.musicClient().tags(section: section, kind: kind) else { return [] }
        tagsSeen[key] = found
        return found
    }

    func rate(_ item: MediaItem, rating: Double?) async throws {
        try await link.musicClient().rate(item, rating: rating)
    }

    /// The track as MP3 from the server's transcoder, about half the size of a lossless original.
    func smallerDownload(of item: MediaItem) async throws -> URLRequest {
        let client = try await link.musicClient()
        guard let url = client.transcodedDownloadURL(for: item, session: "lampion-\(UUID().uuidString)") else { throw MediaError.unavailable }
        return URLRequest(url: url)
    }

    func albums(in library: String, sort: Plex.AlbumSort = .title, start: Int = 0, size: Int = 60) async throws -> Plex.Page {
        try await link.musicClient().albums(section: library, sort: sort, start: start, size: size)
    }

    func artists(in library: String, start: Int = 0, size: Int = 100) async throws -> Plex.Page {
        let page = try await link.musicClient().artists(section: library, start: start, size: size)
        remember(page.items, in: library)
        return page
    }

    func playlists(start: Int = 0, size: Int = 60) async throws -> Plex.Page {
        try await link.musicClient().playlists(start: start, size: size)
    }

    func tracks(of collection: MediaItem) async throws -> [MediaItem] {
        let client = try await link.musicClient()
        switch collection.mediaType {
        case .playlist:
            var all: [MediaItem] = []
            var start = 0
            while true {
                let page = try await client.tracks(playlist: collection.itemId, start: start, size: 200)
                all += page.items
                guard page.hasMore, page.nextOffset > start else { return all }
                start = page.nextOffset
            }
        case .artist:
            return try await firstFound(for: collection) { try await client.tracks(artist: collection.itemId, section: $0, popular: true, size: 20) }
        default:
            return try await client.tracks(album: collection.itemId)
        }
    }

    func albums(of artist: MediaItem) async throws -> [MediaItem] {
        let client = try await link.musicClient()
        return try await firstFound(for: artist) { try await client.albums(artist: artist.itemId, section: $0) }
    }

    /// Plex answers an artist's albums only inside its library; an artist from a shelf may come from any of them.
    private func firstFound(for artist: MediaItem, _ load: (String) async throws -> [MediaItem]) async throws -> [MediaItem] {
        var candidates = artistLibrary[artist.itemId].map { [$0] } ?? []
        candidates += (enabled.isEmpty ? musicLibraries : enabled).map(\.key).filter { !candidates.contains($0) }
        for library in candidates {
            let items = try await load(library)
            if !items.isEmpty {
                artistLibrary[artist.itemId] = library
                return items
            }
        }
        return []
    }

    func recentlyAdded(in library: String, size: Int = 20) async throws -> [MediaItem] {
        try await link.musicClient().recentlyAddedAlbums(section: library, size: size)
    }

    func recentlyPlayed(in library: String, size: Int = 20) async throws -> [MediaItem] {
        try await albums(in: library, sort: .recentlyPlayed, size: size).items
    }

    /// Searches every library shown; playlists belong to the server, so they come once.
    func search(_ query: String) async throws -> MusicLibrary.Found {
        let client = try await link.musicClient()
        var found = MusicLibrary.Found()
        for library in enabled {
            let result = try await client.search(query, section: library.key)
            remember(result.artists, in: library.key)
            found.artists += result.artists
            found.albums += result.albums
            found.tracks += result.tracks
            if found.playlists.isEmpty { found.playlists = result.playlists }
        }
        return found
    }

    /// A listening on some device, named; this iPhone is told apart.
    struct Listening: Identifiable {
        let listening: Plex.Listening
        let device: String
        let isThisPhone: Bool

        var id: String { "\(listening.deviceID)-\(listening.started.timeIntervalSince1970)" }
    }

    @ObservationIgnored private var devices: [Plex.Device]?

    /// Every listening of an album or track on any device, newest first.
    func listenings(of item: MediaItem) async -> [Listening] {
        guard let client = try? await link.musicClient(),
              let plays = try? await client.plays(of: item.itemId) else { return [] }
        if devices == nil { devices = try? await client.devices() }
        let byId = Dictionary((devices ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return plays.listenings().map { listening in
            let device = byId[listening.deviceID]
            return Listening(listening: listening, device: device?.name ?? "", isThisPhone: device?.clientIdentifier == link.clientId)
        }
    }

    private func remember(_ artists: [MediaItem], in library: String) {
        for artist in artists where artist.mediaType == .artist { artistLibrary[artist.itemId] = library }
    }

    /// Forgets the server's libraries on sign-out; the choice of their use stays for the next sign-in.
    func clear() {
        libraries = []
        artistLibrary = [:]
        devices = nil
        librariesError = nil
        ActiveProfile.defaults.removeObject(forKey: Self.librariesKey)
    }
}
