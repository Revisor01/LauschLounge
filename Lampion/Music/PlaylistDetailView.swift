import SwiftUI
import LampionKit

/// A playlist with its tracks.
struct PlaylistDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var full: MediaItem?
    @State private var tracks: [MediaItem] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow

    private var playlist: MediaItem { full ?? item }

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
                        SourceBadges(item: playlist, size: 14)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                PlayButtons(
                    play: {
                        if let first = tracks.first, model.playDownloaded(tracks, from: first) { return }
                        model.play(playlist, option: .replace)
                    },
                    shuffle: { model.play(tracks.shuffled(), option: .replace) },
                    radio: { model.startRadio(playlist) },
                    shuffleDisabled: tracks.isEmpty
                )
                CollectionDownloadButton(tracks: tracks, collection: playlist)
            }
            .padding()
            ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                TrackLine(track: track) {
                    if !model.playDownloaded(tracks, from: track) { model.play(playlist, from: track) }
                }
            }
            DetailState(loading: loading, failed: failed, isEmpty: tracks.isEmpty)
            if !tracks.isEmpty {
                AvailableOn(item: playlist).padding()
            }
        }
        .task(id: model.client != nil) { await load() }
    }

    private func load() async {
        guard let client = model.client else { return }
        loading = true
        defer { loading = false }
        async let detail = try? client.item(uri: item.uri)
        do {
            tracks = try await client.playlistTracks(item)
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
        if let detail = await detail { full = detail }
    }
}
