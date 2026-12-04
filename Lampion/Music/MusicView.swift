import SwiftUI
import LampionKit

/// The parts of the music tab.
enum MusicSection: Hashable {
    case home, albums, artists, playlists, tracks
}

/// Music tab: a start screen with shelves, then the library by kind, all narrowed by one source filter.
struct MusicView: View {
    @Environment(AppModel.self) private var model
    @State private var section: MusicSection = .home
    @State private var showsQueue = false

    var body: some View {
        Group {
            switch section {
            case .home: MusicHomeView { section = $0 }
            case .albums: LibraryGrid(section: .albums, musicArea: true)
            case .artists: LibraryList(section: .artists, musicArea: true)
            case .playlists: LibraryList(section: .playlists, musicArea: true)
            case .tracks: LibraryList(section: .tracks, musicArea: true)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 10) {
                Picker("Section", selection: $section) {
                    Text("Home").tag(MusicSection.home)
                    Text("Albums").tag(MusicSection.albums)
                    Text("Artists").tag(MusicSection.artists)
                    Text("Playlists").tag(MusicSection.playlists)
                    Text("Tracks").tag(MusicSection.tracks)
                }
                .pickerStyle(.segmented)
                SourceFilterMenu()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .navigationTitle("Music")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    DownloadedMusicView()
                } label: {
                    Label("Downloaded", systemImage: "arrow.down.circle")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Queue", systemImage: "list.bullet") { showsQueue = true }
            }
        }
        .sheet(isPresented: $showsQueue) {
            QueueEditorView()
                .presentationDetents([.medium, .large])
        }
        .task(id: model.client != nil) { await model.loadMusicSources() }
    }
}

/// Narrows the whole music area to one source.
struct SourceFilterMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var music = model.music
        Menu {
            Picker("Source", selection: $music.selectedSource) {
                Text("All Sources").tag(String?.none)
                ForEach(music.sources) { source in
                    Text(verbatim: source.name).tag(String?.some(source.instanceId))
                }
            }
        } label: {
            if let selected = music.sources.first(where: { $0.instanceId == music.selectedSource }) {
                SourceBadge(source: selected.source, size: 24, filled: true)
            } else {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title3)
            }
        }
        .accessibilityLabel(Text("Source: \(music.selectedSourceName ?? String(localized: "All Sources"))"))
        .disabled(music.sources.isEmpty)
    }
}

/// The start screen: what was played, what is new, favorites and a few albums to stumble upon.
struct MusicHomeView: View {
    @Environment(AppModel.self) private var model
    var open: (MusicSection) -> Void

    var body: some View {
        let home = model.music.home
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                DownloadedShelf()
                if let home {
                    Shelf(title: "Recently Played", items: home.recentlyPlayed)
                    Shelf(title: "Recently Added", items: home.recentAlbums) { open(.albums) }
                    Shelf(title: "New Tracks", items: home.recentTracks) { open(.tracks) }
                    Shelf(title: "Favorites", items: home.favorites)
                    Shelf(title: "Playlists", items: home.playlists) { open(.playlists) }
                    Shelf(title: "Picks for You", items: home.picks)
                }
            }
            .padding(.vertical, 12)
        }
        .overlay {
            if home == nil, model.downloadedMusic.isEmpty {
                ProgressView()
            } else if home?.isEmpty == true {
                ContentUnavailableView(
                    "Nothing here yet",
                    systemImage: "music.note.house",
                    description: Text("Add a music source in Music Assistant, then it shows up here.")
                )
            }
        }
        .task(id: HomeKey(connected: model.client != nil, source: model.music.selectedSource)) {
            await model.loadMusicHome()
        }
        .refreshable { await model.loadMusicHome(force: true) }
    }

    private struct HomeKey: Hashable {
        let connected: Bool
        let source: String?
    }
}

/// A row of covers that scrolls sideways.
struct Shelf: View {
    let title: LocalizedStringKey
    let items: [MediaItem]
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
                            CoverCell(item: item, showsSource: true).frame(width: 140)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }
}
