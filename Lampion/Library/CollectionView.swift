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

    private var isCurrent: Bool { model.isCurrent(item) }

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

/// One field for everything: music from every connected source, books, podcasts and stations.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var music: MusicLibrary.Found?
    @State private var books: [MediaItem] = []
    @State private var podcasts: [MediaItem] = []
    @State private var stations: [MediaItem] = []
    @State private var searching = false

    private var isEmpty: Bool {
        (music?.isEmpty ?? true) && books.isEmpty && podcasts.isEmpty && stations.isEmpty
    }

    var body: some View {
        List {
            if let music {
                section("Artists", music.artists)
                section("Albums", music.albums)
                section("Tracks", music.tracks)
                section("Playlists", music.playlists)
            }
            section("Audiobooks", books)
            section("Podcasts", podcasts)
            if !stations.isEmpty {
                Section("Radio") {
                    ForEach(stations) { StationRow(station: $0) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if query.count < 2 {
                ContentUnavailableView("Search everything", systemImage: "magnifyingglass", description: Text("Artists, albums, tracks, audiobooks, podcasts and stations from all sources."))
            } else if searching, isEmpty {
                ProgressView()
            } else if isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: Text("Artists, albums, stations …"))
        .task(id: query) { await search() }
    }

    private func search() async {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else {
            music = nil
            books = []
            podcasts = []
            stations = []
            return
        }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        async let foundMusic = model.showsMusic ? model.music.search(needle) : MusicLibrary.Found()
        async let foundBooks = model.showsAudiobooks ? await model.books.search(needle)?.books ?? [] : []
        async let foundStations = model.showsRadio ? (try? await model.radio.search(needle)) ?? [] : []
        let shows = model.showsPodcasts ? model.feeds.podcasts.filter { $0.name.localizedStandardContains(needle) || $0.subtitle.localizedStandardContains(needle) } : []
        let results = await (foundMusic, foundBooks, shows, foundStations)
        guard !Task.isCancelled else { return }
        music = results.0
        books = results.1
        podcasts = results.2
        stations = Array(results.3.prefix(10))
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
