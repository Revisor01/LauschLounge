import SwiftUI
import LampionKit

/// Which kind of media a search looks through.
enum SearchScope: Hashable, CaseIterable {
    case all, music, audiobooks, podcasts, radio

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .music: "Music"
        case .audiobooks: "Audiobooks"
        case .podcasts: "Podcasts"
        case .radio: "Radio"
        }
    }

    func includes(_ kind: SearchScope) -> Bool { self == .all || self == kind }
}

/// One field for everything, narrowed to one kind of media if wanted.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var scope: SearchScope = .all

    private var scopes: [SearchScope] {
        [.all] + [(SearchScope.music, model.showsMusic), (.audiobooks, model.showsAudiobooks), (.podcasts, model.showsPodcasts), (.radio, model.showsRadio)]
            .filter(\.1).map(\.0)
    }

    var body: some View {
        SearchResults(query: query, scope: scope)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: Text("Artists, books, podcasts …"))
            .searchScopes($scope) {
                ForEach(scopes, id: \.self) { Text($0.title).tag($0) }
            }
    }
}

/// The hits for a query: music, audiobooks, podcasts with their episodes, stations and new podcasts.
struct SearchResults: View {
    @Environment(AppModel.self) private var model
    let query: String
    var scope: SearchScope = .all
    @State private var music: MusicLibrary.Found?
    @State private var books: [MediaItem] = []
    @State private var podcasts: [MediaItem] = []
    @State private var episodes: [Episode] = []
    @State private var stations: [MediaItem] = []
    @State private var directory: [PodcastSearch.Result] = []
    @State private var searching = false
    @State private var open: Set<String> = []
    @State private var following: URL?

    struct Episode: Identifiable {
        let episode: MediaItem
        let podcast: MediaItem
        var id: String { episode.uri }
    }

    private static let collapsed = 5

    private var isEmpty: Bool {
        (music?.isEmpty ?? true) && books.isEmpty && podcasts.isEmpty && episodes.isEmpty && stations.isEmpty && directory.isEmpty
    }

    var body: some View {
        List {
            if let music {
                section("Artists", music.artists) { MediaRow(item: $0) }
                section("Albums", music.albums) { MediaRow(item: $0) }
                section("Tracks", music.tracks) { MediaRow(item: $0) }
            }
            section("Audiobooks", books) { AudiobookRow(item: $0) }
            section("Podcasts", podcasts) { MediaRow(item: $0) }
            section("Episodes", episodes) { EpisodeResultRow(found: $0) }
            if let music {
                section("Playlists", music.playlists) { MediaRow(item: $0) }
            }
            section("Radio", stations) { StationRow(station: $0) }
            section("New Podcasts", directory) { result in
                DirectoryRow(result: result, following: following) { follow(result.feed) }
            }
        }
        .listStyle(.plain)
        .overlay {
            if query.trimmingCharacters(in: .whitespaces).count < 2 {
                ContentUnavailableView("Search everything", systemImage: "magnifyingglass", description: Text("Artists, albums, tracks, audiobooks, podcasts and stations from all sources."))
            } else if searching, isEmpty {
                ProgressView()
            } else if isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .task(id: "\(scope)|\(query)") { await search() }
    }

    /// The first few hits, the rest on demand.
    @ViewBuilder
    private func section<Item: Identifiable, Row: View>(_ title: LocalizedStringKey, _ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        if !items.isEmpty {
            let key = "\(title)"
            let showsAll = open.contains(key)
            let total = String(items.count)
            Section {
                ForEach(showsAll ? items : Array(items.prefix(Self.collapsed))) { row($0) }
                if items.count > Self.collapsed {
                    Button {
                        withAnimation(.snappy) {
                            if showsAll { open.remove(key) } else { open.insert(key) }
                        }
                    } label: {
                        if showsAll { Text("Show Less") } else { Text("Show All (\(total))") }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            } header: {
                Text(title)
            }
        }
    }

    private func search() async {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else {
            music = nil
            books = []
            podcasts = []
            episodes = []
            stations = []
            directory = []
            open = []
            return
        }
        let music = model.showsMusic && scope.includes(.music)
        let audiobooks = model.showsAudiobooks && scope.includes(.audiobooks)
        let podcasts = model.showsPodcasts && scope.includes(.podcasts)
        let radio = model.showsRadio && scope.includes(.radio)
        // Waits for a pause in typing, so not every letter becomes a request.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        open = []

        // What the app already holds shows at once; the servers' answers follow.
        books = audiobooks ? BookSearch.matches(needle, in: model.books.books, series: model.books.series) : []
        if podcasts { findPodcasts(needle) } else { self.podcasts = []; episodes = [] }

        async let foundMusic = music ? model.music.search(needle) : MusicLibrary.Found()
        async let foundBooks = audiobooks ? await model.books.search(needle) : []
        // A locked child's profile finds only what it holds; servers answer for the child's own account.
        let open = !model.isLocked
        async let foundStations = radio && open ? (try? await model.radio.search(needle)) ?? [] : []
        async let foundDirectory = podcasts && open ? (try? await PodcastSearch.search(needle)) ?? [] : []
        let results = await (foundMusic, foundBooks, foundStations, foundDirectory)
        guard !Task.isCancelled else { return }
        self.music = music ? results.0 : nil
        books = [books, results.1].sequenced
        stations = Array(results.2.prefix(20))
        directory = results.3.filter { !model.feeds.isSubscribed($0.feed) }
    }

    /// Followed shows by name or author, and their episodes by title, newest first.
    private func findPodcasts(_ needle: String) {
        let query = SearchQuery(needle)
        let shows = model.feeds.podcasts
        podcasts = shows.filter { query.coversAll([$0.name, $0.subtitle]) }
        episodes = shows.flatMap { show in
            model.feeds.episodes(of: show)
                // The show's name may supply words, but not all of them, or every episode of it would match.
                .filter { query.rank($0.name) != nil || (query.coversAll([$0.name, show.name]) && !query.coversAll([show.name])) }
                .map { Episode(episode: $0, podcast: show) }
        }
        .sorted { ($0.episode.released ?? .distantPast) > ($1.episode.released ?? .distantPast) }
    }

    private func follow(_ feed: URL) {
        following = feed
        Task {
            defer { following = nil }
            _ = try? await model.feeds.subscribe(feed)
            findPodcasts(query.trimmingCharacters(in: .whitespaces))
            directory.removeAll { $0.feed == feed }
        }
    }
}

/// An episode found in a followed podcast: opens its page.
private struct EpisodeResultRow: View {
    let found: SearchResults.Episode

    var body: some View {
        NavigationLink {
            EpisodeDetailView(episode: found.episode, podcast: found.podcast)
        } label: {
            HStack(spacing: 12) {
                ItemArtwork(item: found.episode.thumb == nil ? found.podcast : found.episode, size: 120, cornerRadius: 6)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: found.episode.name)
                        .lineLimit(2)
                    let date = found.episode.released.map { formatDay($0) }
                    Text(verbatim: [found.podcast.name, date].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

/// A podcast from the directory, followed with one tap.
private struct DirectoryRow: View {
    let result: PodcastSearch.Result
    let following: URL?
    let follow: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: result.artwork, mediaType: .podcast, cornerRadius: 6)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: result.name).lineLimit(2)
                Text(verbatim: result.author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: follow) {
                if following == result.feed {
                    ProgressView()
                } else {
                    Image(systemName: "plus.circle.fill")
                        .symbolRenderingMode(.hierarchical)
                        .font(.title2)
                        .foregroundStyle(Theme.accent)
                }
            }
            .buttonStyle(.borderless)
            .disabled(following != nil)
            .accessibilityLabel(Text("Follow \(result.name)"))
        }
    }
}
