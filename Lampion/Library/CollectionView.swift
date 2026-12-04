import SwiftUI
import LampionKit

/// Opens the page that fits an item: album, artist, playlist or podcast.
struct CollectionView: View {
    let item: MediaItem

    var body: some View {
        switch item.mediaType {
        case .album: AlbumDetailView(item: item)
        case .artist: ArtistDetailView(item: item)
        case .playlist: PlaylistDetailView(item: item)
        case .podcast: PodcastDetailView(podcast: item)
        default: ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle")
        }
    }
}

/// A track inside an album, a playlist or an artist's list.
struct TrackRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var numbered = false
    /// The artist line is left out where it would repeat the page's artist.
    var showsArtist = true

    private var isCurrent: Bool {
        model.currentQueue?.currentItem?.mediaItem?.uri == item.uri
    }

    var body: some View {
        HStack(spacing: 12) {
            if numbered {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: model.isPlaying)
                            .foregroundStyle(Theme.accent)
                    } else if let number = item.trackNumber, number > 0 {
                        Text("\(number)").foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .frame(width: 26, alignment: .trailing)
            } else {
                ItemArtwork(item: item, size: 120, cornerRadius: 4)
                    .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                let line = [showsArtist ? item.subtitle : "", item.version ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if model.music.isFavorite(item) {
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Favorite")
            }
            DownloadBadge(item: item)
            SourceBadges(item: item, size: 14)
            Text(formatDuration(item.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Menu {
                MediaActions(item: item)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More")
        }
        .contentShape(Rectangle())
    }
}

/// One field for everything; the library comes before streaming.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: SearchResults?
    @State private var searching = false

    var body: some View {
        List {
            if let results {
                // Audiobook services only show up under audiobooks and podcasts.
                section("Artists", results.artists.musicOnly)
                section("Albums", results.albums.musicOnly)
                section("Tracks", results.tracks.musicOnly)
                section("Playlists", results.playlists.musicOnly)
                section("Audiobooks", results.audiobooks)
                section("Podcasts", results.podcasts)
                section("Radio", results.radio)
            }
        }
        .listStyle(.plain)
        .overlay {
            if searching && results == nil {
                ProgressView()
            } else if let results, results.isEmpty || shown(results) == 0 {
                ContentUnavailableView.search(text: query)
            } else if query.isEmpty {
                ContentUnavailableView("Search everything", systemImage: "magnifyingglass", description: Text("Artists, albums, tracks, audiobooks, podcasts and stations from all sources."))
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Artists, albums, stations …"))
        .task(id: query) {
            guard query.count >= 2 else { results = nil; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let client = model.client else { return }
            searching = true
            defer { searching = false }
            let found = try? await client.search(query, limit: 12)
            if !Task.isCancelled { results = found?.libraryFirst() }
        }
    }

    private func shown(_ results: SearchResults) -> Int {
        results.artists.musicOnly.count + results.albums.musicOnly.count + results.tracks.musicOnly.count
            + results.playlists.musicOnly.count + results.audiobooks.count + results.podcasts.count + results.radio.count
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [MediaItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { MediaRow(item: $0) }
            }
        }
    }
}
