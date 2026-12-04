import SwiftUI
import LampionKit

/// Music tab: a start screen with shelves, then albums, artists and playlists of the chosen source.
struct MusicView: View {
    @Environment(AppModel.self) private var model
    @State private var section: MusicSection = .home
    @State private var showsQueue = false

    var body: some View {
        Group {
            if let source = model.music.source {
                switch section {
                case .home: MusicHomeView { section = $0 }
                case .albums: LibraryGrid(pager: model.music.pager(.albums, source))
                case .artists: LibraryList(pager: model.music.pager(.artists, source))
                case .playlists: LibraryList(pager: model.music.pager(.playlists, source))
                }
            } else {
                ContentUnavailableView("No music source", systemImage: "music.note", description: Text("Connect Plex or Spotify in Settings."))
            }
        }
        .id(model.music.source)
        .task { await model.plexMusic.loadLibraries() }
        .safeAreaInset(edge: .top, spacing: 0) {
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
    }
}

/// Switches between the Plex libraries and Spotify when there is more than one.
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
                        SourceBadge(source: MediaSource(domain: source.kind.rawValue), size: 24, filled: true)
                        if music.sources.filter({ $0.kind == .plex }).count > 1 {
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
    var open: (MusicSection) -> Void

    var body: some View {
        let home = model.music.home
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                DownloadedShelf()
                if let home {
                    Shelf(title: "Recently Played", items: home.recentlyPlayed)
                    Shelf(title: model.music.source?.kind == .spotify ? "Your Albums" : "Recently Added", items: home.recentAlbums) { open(.albums) }
                    if !home.tracks.isEmpty {
                        TrackShelf(title: "Liked Songs", tracks: home.tracks)
                    }
                    Shelf(title: "Playlists", items: home.playlists) { open(.playlists) }
                }
            }
            .padding(.vertical, 12)
        }
        .overlay {
            if home == nil {
                if let failed = model.music.homeError {
                    ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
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
                            CoverCell(item: item).frame(width: 140)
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
