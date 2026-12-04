import Foundation
import Observation
import LampionKit

/// Browsing and playing the Plex music library; one music library is used, the first the server has.
@MainActor
@Observable
final class PlexMusicStore {
    @ObservationIgnored private let link: PlexLink
    @ObservationIgnored private var section: String?

    init(link: PlexLink) {
        self.link = link
    }

    func imageURL(path: String, size: Int) -> URL? {
        link.musicClientNow?.imageURL(path: path, size: max(size, 200))
    }

    func source(of item: MediaItem) async throws -> PlaybackSource {
        let client = try await link.musicClient()
        guard let url = client.streamURL(for: item) else { throw MediaError.unavailable }
        return PlaybackSource(url: url)
    }

    private func music() async throws -> (PlexMusicClient, String) {
        let client = try await link.musicClient()
        if let section { return (client, section) }
        guard let first = try await client.sections().first else {
            throw MAError.server(code: 0, details: String(localized: "This Plex server has no music library."))
        }
        section = first.key
        return (client, first.key)
    }

    func albums(sort: Plex.AlbumSort = .title, start: Int = 0, size: Int = 60) async throws -> Plex.Page {
        let (client, section) = try await music()
        return try await client.albums(section: section, sort: sort, start: start, size: size)
    }

    func artists(start: Int = 0, size: Int = 100) async throws -> Plex.Page {
        let (client, section) = try await music()
        return try await client.artists(section: section, start: start, size: size)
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
            let (_, section) = try await music()
            return try await client.tracks(artist: collection.itemId, section: section, popular: true, size: 20)
        default:
            return try await client.tracks(album: collection.itemId)
        }
    }

    func albums(of artist: MediaItem) async throws -> [MediaItem] {
        let (client, section) = try await music()
        return try await client.albums(artist: artist.itemId, section: section)
    }

    func recentlyAdded(size: Int = 20) async throws -> [MediaItem] {
        let (client, section) = try await music()
        return try await client.recentlyAddedAlbums(section: section, size: size)
    }

    func recentlyPlayed(size: Int = 20) async throws -> [MediaItem] {
        try await albums(sort: .recentlyPlayed, size: size).items
    }

    func search(_ query: String) async throws -> Plex.SearchResults {
        let (client, section) = try await music()
        return try await client.search(query, section: section)
    }

    func clear() {
        section = nil
    }
}
