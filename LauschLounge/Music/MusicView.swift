import SwiftUI
import LauschLoungeKit

/// Music tab: a start screen with shelves, then albums, artists and playlists, of all sources together or of one.
struct MusicView: View {
    @Environment(AppModel.self) private var model
    @State private var section: MusicSection = .home
    @State private var query = ""

    var body: some View {
        Group {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                SearchResults(query: query, scope: .music)
            } else if let source = model.music.source {
                switch section {
                case .home: MusicHomeView(header: header) { section = $0 }
                case .albums: LibraryGrid(pager: model.music.pager(.albums, source), header: header)
                case .artists: LibraryList(pager: model.music.pager(.artists, source), header: header)
                case .playlists: LibraryList(pager: model.music.pager(.playlists, source), header: header)
                }
            } else {
                ContentUnavailableView("No music source", systemImage: "music.note", description: Text("Connect Plex, Jellyfin or a Subsonic server in Settings."))
            }
        }
        .id(model.music.source)
        .task { await model.plexMusic.loadLibraries() }
        .navigationTitle("Music")
        .searchable(text: $query, prompt: Text("Artists, albums, tracks"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    DownloadedMusicView()
                } label: {
                    Label("Downloaded", systemImage: "arrow.down.circle")
                }
            }
        }
    }

    /// The section switch scrolls with the page, as on the other tabs.
    private var header: AnyView {
        AnyView(
            HStack(spacing: 10) {
                Picker("Section", selection: $section) {
                    Text("Home").tag(MusicSection.home)
                    Text("Albums").tag(MusicSection.albums)
                    Text("Artists").tag(MusicSection.artists)
                    Text("Playlists").tag(MusicSection.playlists)
                }
                .pickerStyle(.segmented)
                SourceMenu()
            }
        )
    }
}

/// Switches between all sources together and the single libraries when there is more than one.
struct SourceMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let music = model.music
        if music.sources.count > 1 {
            Menu {
                ForEach(music.sources) { source in
                    Button {
                        music.chosen = source.id
                    } label: {
                        if music.source == source { Label(source.name, systemImage: "checkmark") } else { Text(source.name) }
                    }
                }
            } label: {
                if let source = music.source {
                    HStack(spacing: 6) {
                        if source.kind == .all {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 24, height: 24)
                        } else {
                            SourceBadge(source: MediaSource(domain: source.kind.rawValue), size: 24, filled: true)
                        }
                        if source.kind == .plex, music.sources.filter({ $0.kind == .plex }).count > 1 {
                            Text(verbatim: source.name).font(.subheadline).lineLimit(1)
                        }
                    }
                }
            }
            .accessibilityLabel(Text("Source: \(music.source?.name ?? "")"))
        }
    }
}

/// The start screen: what was played, what is new, liked songs and playlists.
struct MusicHomeView: View {
    @Environment(AppModel.self) private var model
    var header: AnyView
    var open: (MusicSection) -> Void
    @State private var query = ""
    @State private var found: MusicLibrary.Found?

    private var searching: Bool { query.trimmingCharacters(in: .whitespaces).count >= 2 }

    var body: some View {
        let home = model.music.home
        let mixed = model.music.source?.kind == .all
        ScrollView {
            header
                .padding(.horizontal)
                .padding(.vertical, 8)
            if searching {
                results
            } else {
                LazyVStack(alignment: .leading, spacing: 28) {
                    DownloadedShelf()
                    if let home {
                        Shelf(title: "Recently Played", items: home.recentlyPlayed, showsSource: mixed)
                        Shelf(title: "Most Played", items: home.mostPlayed, showsSource: mixed)
                        Shelf(title: "Recently Added", items: home.recentAlbums, showsSource: mixed) { open(.albums) }
                        Shelf(title: "Your Albums", items: home.savedAlbums) { open(.albums) }
                        if !home.tracks.isEmpty {
                            TrackShelf(title: "Liked Songs", tracks: home.tracks)
                        }
                        Shelf(title: "Playlists", items: home.playlists, showsSource: mixed) { open(.playlists) }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .searchable(text: $query, prompt: Text("Artists, albums, tracks"))
        .task(id: query) { await search() }
        .overlay {
            if searching {
                if found == nil {
                    ProgressView()
                } else if found?.isEmpty == true {
                    ContentUnavailableView.search(text: query)
                }
            } else if home == nil {
                if let failed = model.music.homeError {
                    ContentUnavailableView {
                        Label("Could not load", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(failed)
                    } actions: {
                        Button("Try Again") { Task { await model.music.loadHome(force: true) } }
                    }
                } else if model.downloadedMusic.isEmpty {
                    ProgressView()
                }
            } else if home?.isEmpty == true {
                ContentUnavailableView("Nothing here yet", systemImage: "music.note.house")
            }
        }
        .task(id: model.music.source) { await model.music.loadHome() }
        .refreshable { await model.music.loadHome(force: true) }
    }

    /// Results from all music sources, in the order of the search tab.
    private var results: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if let found {
                ForEach([("Artists", found.artists), ("Albums", found.albums), ("Tracks", found.tracks), ("Playlists", found.playlists)], id: \.0) { title, items in
                    if !items.isEmpty {
                        DetailSectionTitle(title: LocalizedStringKey(title))
                        ForEach(items) { item in
                            MediaRow(item: item, showsSources: model.music.sources.count > 1)
                                .padding(.horizontal)
                                .padding(.vertical, 6)
                        }
                    }
                }
            }
        }
    }

    private func search() async {
        found = nil
        guard searching else { return }
        // Waits for a pause in typing, so not every letter becomes a request.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        let result = await model.music.search(query.trimmingCharacters(in: .whitespaces))
        guard !Task.isCancelled else { return }
        found = result
    }
}

/// A row of covers that scrolls sideways.
struct Shelf: View {
    let title: LocalizedStringKey
    let items: [MediaItem]
    var showsSource = false
    var showAll: (() -> Void)?

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.title3.weight(.semibold))
                    Spacer()
                    if let showAll {
                        Button("Show All", action: showAll).font(.subheadline)
                    }
                }
                .padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(items) { item in
                            CoverCell(item: item, showsSource: showsSource).frame(width: Appearance.shared.cover(140))
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }
}

/// A few tracks in a column; a tap plays them in a row from there.
struct TrackShelf: View {
    @Environment(AppModel.self) private var model
    let title: LocalizedStringKey
    let tracks: [MediaItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal)
            ForEach(tracks.prefix(6)) { track in
                TrackLine(track: track) { model.play(tracks, startingAt: track) }
            }
        }
    }
}
