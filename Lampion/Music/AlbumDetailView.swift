import SwiftUI
import LampionKit

/// An album: cover in its own light, year, artist, tracks by disc.
struct AlbumDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var tracks: [MediaItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow

    private var album: MediaItem { item }

    var body: some View {
        let discs = DiscGroup.group(tracks)
        let albumArtists = album.artists.map(\.name)
        DetailPage(item: album, glow: glow) {
            header
            ForEach(discs) { disc in
                if discs.count > 1 {
                    Label("Disc \(disc.disc)", systemImage: "opticaldisc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                }
                ForEach(disc.tracks) { track in
                    TrackLine(track: track, numbered: true, showsArtist: track.artists.map(\.name) != albumArtists) {
                        model.play(collection: album, tracks: tracks, startingAt: track)
                    }
                }
            }
            DetailState(loading: loading, failed: failed, isEmpty: tracks.isEmpty)
            if !tracks.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(tracks.count) tracks · \(totalDuration(tracks))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    AvailableOn(item: album)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
        .task { await load() }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ItemArtwork(item: album, size: 600, cornerRadius: 14) { glow = $0 }
                .frame(maxWidth: 260)
                .shadow(color: glow.opacity(0.45), radius: 28, y: 12)
            VStack(spacing: 4) {
                Text(album.name)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    ForEach(album.artists, id: \.self) { artist in
                        NavigationLink(value: MediaItem(reference: artist, as: .artist)) {
                            Text(artist.name).foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.body.weight(.medium))
                .lineLimit(1)
                HStack(spacing: 6) {
                    if let year = album.year, year > 0 {
                        Text(verbatim: String(year))
                    }
                    SourceBadges(item: album, size: 14)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            PlayButtons(
                play: { model.play(collection: album, tracks: tracks) },
                shuffle: { model.play(collection: album, tracks: tracks, shuffle: true) },
                shuffleDisabled: tracks.isEmpty
            )
            .disabled(tracks.isEmpty)
            if album.provider != Spotify.provider {
                CollectionDownloadButton(tracks: tracks, collection: album)
            }
        }
        .padding()
    }

    private func load() async {
        guard tracks.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            tracks = try await model.music.tracks(of: item)
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
    }
}
