import SwiftUI
import LampionKit

/// An album, playlist, artist or podcast with its contents.
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var children: [MediaItem] = []
    @State private var loading = true
    @State private var failed: String?

    var body: some View {
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                ForEach(children) { child in
                    if child.mediaType.opensAsCollection {
                        MediaRow(item: child)
                    } else {
                        Button {
                            playAll(from: child)
                        } label: {
                            TrackRow(item: child, numbered: item.mediaType == .album)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { MediaActions(item: child) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if loading && children.isEmpty {
                ProgressView()
            } else if let failed, children.isEmpty {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.client != nil) { await load() }
    }

    private var header: some View {
        VStack(spacing: 16) {
            ItemArtwork(item: item, size: 600, cornerRadius: 12)
                .frame(maxWidth: 240)
                .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
            VStack(spacing: 4) {
                Text(item.name)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .foregroundStyle(.secondary)
                }
            }
            if item.mediaType != .artist {
                HStack(spacing: 12) {
                    Button {
                        model.play(item, option: .replace)
                    } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        let shuffled = children.filter { !$0.mediaType.opensAsCollection }.shuffled()
                        if !shuffled.isEmpty { model.play(shuffled, option: .replace) }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(children.isEmpty)
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding()
    }

    private func playAll(from child: MediaItem) {
        if item.mediaType == .podcast {
            model.play(child)
        } else {
            model.play(children.filter { !$0.mediaType.opensAsCollection }, startingAt: child)
        }
    }

    private func load() async {
        guard let client = model.client else { return }
        loading = true
        defer { loading = false }
        do {
            children = switch item.mediaType {
            case .album: try await client.albumTracks(item)
            case .playlist: try await client.playlistTracks(item)
            case .artist: try await client.artistAlbums(item)
            case .podcast: try await client.podcastEpisodes(item)
            default: []
            }
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }
}

/// A track or episode inside a collection.
struct TrackRow: View {
    let item: MediaItem
    var numbered = false

    var body: some View {
        HStack(spacing: 12) {
            if numbered, let number = item.trackNumber, number > 0 {
                Text("\(number)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 24, alignment: .trailing)
            } else {
                ItemArtwork(item: item, size: 120, cornerRadius: 4)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .foregroundStyle(item.fullyPlayed == true ? .secondary : .primary)
                if !numbered, !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let progress = item.progress {
                    ProgressView(value: progress).tint(Theme.accent)
                }
            }
            Spacer(minLength: 8)
            Text(formatDuration(item.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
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
                section("Artists", results.artists)
                section("Albums", results.albums)
                section("Tracks", results.tracks)
                section("Playlists", results.playlists)
                section("Audiobooks", results.audiobooks)
                section("Podcasts", results.podcasts)
                section("Radio", results.radio)
            }
        }
        .listStyle(.plain)
        .overlay {
            if searching && results == nil {
                ProgressView()
            } else if let results, results.isEmpty {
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

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ items: [MediaItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { MediaRow(item: $0) }
            }
        }
    }
}
