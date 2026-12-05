import SwiftUI
import LampionKit

/// An artist: the most played tracks where the source knows them, then the albums, newest first.
struct ArtistDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var topTracks: [MediaItem] = []
    @State private var albums: [MediaItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow
    @State private var showsAllTracks = false
    @State private var spotifyAlbums: [MediaItem] = []
    @State private var spotifyTracks: [MediaItem] = []

    private var artist: MediaItem { item }
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(140)), spacing: 14, alignment: .top)] }

    var body: some View {
        DetailPage(item: artist, glow: glow) {
            header
            if !topTracks.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    DetailSectionTitle(title: "Top Tracks")
                    if topTracks.count > 5 {
                        Button(showsAllTracks ? "Show Less" : "Show All") { withAnimation { showsAllTracks.toggle() } }
                            .font(.subheadline)
                            .padding(.trailing)
                    }
                }
                ForEach(topTracks.prefix(showsAllTracks ? 50 : 5)) { track in
                    TrackLine(track: track, showsArtist: false) { model.play(topTracks, startingAt: track) }
                }
            }
            if !albums.isEmpty {
                DetailSectionTitle(title: "Albums")
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(albums) { album in
                        CoverCell(item: album, caption: album.year.flatMap { $0 > 0 ? String($0) : nil })
                    }
                }
                .padding(.horizontal)
            }
            if !spotifyAlbums.isEmpty || !spotifyTracks.isEmpty {
                DetailSectionTitle(title: "On Spotify")
                ForEach(spotifyTracks) { track in
                    TrackLine(track: track, showsArtist: false) { model.play(spotifyTracks, startingAt: track) }
                }
                if !spotifyAlbums.isEmpty {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(spotifyAlbums) { album in
                            CoverCell(item: album, caption: album.year.flatMap { $0 > 0 ? String($0) : nil })
                        }
                    }
                    .padding(.horizontal)
                }
            }
            DetailState(loading: loading, failed: failed, isEmpty: topTracks.isEmpty && albums.isEmpty)
            if !loading, failed == nil, topTracks.isEmpty, albums.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "music.mic", description: Text("No albums or tracks for this artist."))
            }
        }
        .task { await load() }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ItemArtwork(item: artist, size: 600) { glow = $0 }
                .frame(maxWidth: 200)
                .shadow(color: glow.opacity(0.45), radius: 28, y: 12)
            Text(artist.name)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
            if !topTracks.isEmpty {
                PlayButtons(
                    play: { model.play(topTracks) },
                    shuffle: { model.play(topTracks, shuffle: true) }
                )
            }
        }
        .padding()
    }

    private func load() async {
        guard albums.isEmpty, topTracks.isEmpty else { return }
        loading = true
        defer { loading = false }
        // Spotify gives apps in development mode no top tracks, so only Plex is asked.
        async let top = artist.provider == "plex" ? (try? model.music.tracks(of: artist)) ?? [] : []
        do {
            albums = try await model.music.albums(of: artist).newestFirst
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
        topTracks = await top
        await loadSpotify()
    }

    /// What Spotify has of a library artist beyond the library; the receiver lists no albums, so it gives tracks.
    private func loadSpotify() async {
        guard artist.provider == "plex", let match = await model.music.spotifyArtist(named: artist.name) else { return }
        let found = (try? await model.music.albums(of: match)) ?? []
        spotifyAlbums = MusicMatch.missing(found, from: albums).newestFirst
        if found.isEmpty { spotifyTracks = Array(((try? await model.music.tracks(of: match)) ?? []).prefix(10)) }
    }
}

private extension Array where Element == MediaItem {
    var newestFirst: [MediaItem] {
        enumerated().sorted { a, b in
            let left = a.element.year ?? 0, right = b.element.year ?? 0
            return left == right ? a.offset < b.offset : left > right
        }.map(\.element)
    }
}
