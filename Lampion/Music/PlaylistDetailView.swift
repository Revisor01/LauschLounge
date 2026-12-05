import SwiftUI
import LampionKit

/// A playlist with its tracks.
struct PlaylistDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var tracks: [MediaItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow

    private var playlist: MediaItem { item }

    var body: some View {
        DetailPage(item: playlist, glow: glow) {
            VStack(spacing: 14) {
                ItemArtwork(item: playlist, size: 600, cornerRadius: 14) { glow = $0 }
                    .frame(maxWidth: 240)
                    .shadow(color: glow.opacity(0.45), radius: 28, y: 12)
                VStack(spacing: 4) {
                    Text(playlist.name)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 6) {
                        if !tracks.isEmpty {
                            Text("\(tracks.count) tracks · \(totalDuration(tracks))")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                PlayButtons(
                    play: { model.play(collection: playlist, tracks: tracks) },
                    shuffle: { model.play(collection: playlist, tracks: tracks, shuffle: true) },
                    shuffleDisabled: tracks.isEmpty,
                    duration: tracks.compactMap(\.duration).reduce(0, +)
                ) {
                    if playlist.provider != Spotify.provider { CollectionDownloadIconButton(tracks: tracks, collection: playlist) }
                }
                .disabled(tracks.isEmpty)
            }
            .padding()
            ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                TrackLine(track: track) { model.play(collection: playlist, tracks: tracks, startingAt: track) }
            }
            DetailState(loading: loading, failed: failed, isEmpty: tracks.isEmpty)
            if !tracks.isEmpty {
                AvailableOn(item: playlist).padding()
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard tracks.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            tracks = try await model.music.tracks(of: item)
            model.noteTracks(tracks, of: item)
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
    }
}
