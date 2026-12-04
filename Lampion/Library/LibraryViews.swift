import SwiftUI
import LampionKit

/// Radio stations; one tap plays.
struct RadioView: View {
    var body: some View {
        LibraryList(section: .radios)
            .navigationTitle("Radio")
    }
}

/// Pages through a library section from the server.
@MainActor
@Observable
final class LibraryPager {
    let section: LibrarySection
    private(set) var items: [MediaItem] = []
    private(set) var loading = false
    private(set) var finished = false
    private(set) var failed: String?
    var filter = ""
    /// Provider instances the pages are limited to; empty asks for all.
    var providers: [String] = []
    /// Drops items that only exist on audiobook and podcast services.
    var musicOnly = false
    private var loadedKey: String?
    private var fetched = 0
    private let pageSize = 100

    init(section: LibrarySection) {
        self.section = section
    }

    /// Whether the first page for the current filter and sources has arrived.
    var hasLoaded: Bool { loadedKey == key }

    private var key: String { ([filter] + providers).joined(separator: "\u{1f}") }

    /// Loads the first page only when nothing for the current filter and sources is shown yet.
    func loadIfNeeded(client: MAClient?) async {
        guard loadedKey != key || (items.isEmpty && failed != nil) else { return }
        await reload(client: client)
    }

    func reload(client: MAClient?) async {
        guard let client else { return }
        let wanted = key
        do {
            let page = try await client.library(section, search: filter, providers: providers, limit: pageSize, offset: 0)
            guard wanted == key else { return }
            items = visible(page)
            fetched = page.count
            finished = page.count < pageSize
            loadedKey = wanted
            failed = nil
            if items.isEmpty, !finished { await loadMore(client: client) }
        } catch {
            failed = error.localizedDescription
        }
    }

    func loadMore(client: MAClient?) async {
        guard let client, !loading, !finished else { return }
        loading = true
        defer { loading = false }
        let wanted = key
        do {
            // A page can lose every item to the music filter; the list would then never ask again.
            for _ in 0..<20 {
                let page = try await client.library(section, search: filter, providers: providers, limit: pageSize, offset: fetched)
                guard wanted == key else { return }
                let new = visible(page).filter { new in !items.contains { $0.uri == new.uri } }
                items.append(contentsOf: new)
                fetched += page.count
                finished = page.count < pageSize
                if !new.isEmpty || finished { break }
            }
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }

    private func visible(_ page: [MediaItem]) -> [MediaItem] {
        musicOnly ? page.musicOnly : page
    }
}

/// A plain list for artists, albums, playlists, tracks, podcasts and radio.
struct LibraryList: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    /// In the music area the list follows the source filter and leaves out spoken-word services.
    var musicArea = false

    var body: some View {
        @Bindable var pager = model.pager(for: section)
        List {
            ForEach(pager.items) { item in
                MediaRow(item: item)
                    .onAppear {
                        if item == pager.items.last { Task { await pager.loadMore(client: model.client) } }
                    }
            }
            if pager.loading && !pager.items.isEmpty {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.plain)
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Filter"))
        .task(id: TaskKey(section: section, filter: pager.filter, connected: model.client != nil, source: musicArea ? model.music.selectedSource : nil)) {
            if !pager.filter.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await pager.prepare(musicArea: musicArea, model: model)
            await pager.loadIfNeeded(client: model.client)
        }
        .refreshable { await pager.reload(client: model.client) }
    }
}

extension LibraryPager {
    /// Applies the music area's sources before a load.
    func prepare(musicArea: Bool, model: AppModel) async {
        guard musicArea else { return }
        await model.loadMusicSources()
        musicOnly = true
        providers = model.music.scope
    }
}

/// Covers in a grid, for albums and audiobooks.
struct LibraryGrid: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    var showsInProgress = false
    var musicArea = false
    @State private var inProgress: [MediaItem] = []

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        @Bindable var pager = model.pager(for: section)
        ScrollView {
            if showsInProgress, !inProgress.isEmpty, pager.filter.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Continue Listening")
                        .font(.title3.weight(.semibold))
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(inProgress) { item in
                                CoverCell(item: item).frame(width: 150)
                            }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
            }
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(pager.items) { item in
                    CoverCell(item: item, showsSource: musicArea)
                        .onAppear {
                            if item == pager.items.last { Task { await pager.loadMore(client: model.client) } }
                        }
                }
            }
            .padding()
        }
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, prompt: Text("Filter"))
        .task(id: TaskKey(section: section, filter: pager.filter, connected: model.client != nil, source: musicArea ? model.music.selectedSource : nil)) {
            if !pager.filter.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await pager.prepare(musicArea: musicArea, model: model)
            await pager.loadIfNeeded(client: model.client)
            if showsInProgress, let client = model.client {
                inProgress = ((try? await client.inProgress(limit: 20)) ?? []).filter { $0.mediaType == .audiobook }
            }
        }
        .refreshable { await pager.reload(client: model.client) }
    }
}

private struct TaskKey: Hashable {
    let section: LibrarySection
    let filter: String
    let connected: Bool
    var source: String?
}

/// Empty, loading and error states of a library view.
private struct LibraryState: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager

    var body: some View {
        if pager.items.isEmpty {
            if let failed = pager.failed, model.client != nil, !pager.loading {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if pager.loading || model.client == nil || !pager.hasLoaded {
                ProgressView()
            } else if !pager.filter.isEmpty {
                ContentUnavailableView.search(text: pager.filter)
            } else if pager.musicOnly, let source = model.music.selectedSourceName {
                ContentUnavailableView(
                    "Nothing from this source",
                    systemImage: pager.section.mediaType.symbolName,
                    description: Text("\(source) has nothing in this part of the library.")
                )
            } else {
                ContentUnavailableView(
                    "Nothing here yet",
                    systemImage: pager.section.mediaType.symbolName,
                    description: Text("Add a music source in Music Assistant, then it shows up here.")
                )
            }
        }
    }
}

/// A cover with title and progress; containers open, playable items play.
struct CoverCell: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var showsSource = false
    /// Replaces the artist line where the artist is already known.
    var caption: String?

    var body: some View {
        Group {
            if item.mediaType.opensAsCollection {
                NavigationLink(value: item) { label }
            } else {
                Button { model.play(item) } label: { label }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { MediaActions(item: item) }
    }

    private var label: some View {
        VStack(alignment: item.mediaType == .artist ? .center : .leading, spacing: 6) {
            ItemArtwork(item: item, size: 400, cornerRadius: 10)
                .overlay(alignment: .bottom) {
                    if let progress = item.progress {
                        ProgressView(value: progress)
                            .tint(Theme.accent)
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if showsSource, item.mediaType != .artist {
                        SourceBadges(item: item, size: 18, filled: true).padding(6)
                    }
                }
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(item.mediaType == .artist ? .center : .leading)
            if showsSource, item.mediaType == .artist {
                SourceBadges(item: item, size: 14)
            } else if !(caption ?? item.subtitle).isEmpty {
                Text(verbatim: caption ?? item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

/// One row; containers open, playable items play.
struct MediaRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        Group {
            if item.mediaType.opensAsCollection {
                NavigationLink(value: item) { label }
            } else {
                Button { model.play(item) } label: { label }
                    .buttonStyle(.plain)
            }
        }
        .contextMenu { MediaActions(item: item) }
        .swipeActions(edge: .leading) {
            Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
                .tint(Theme.accent)
        }
        .swipeActions(edge: .trailing) {
            Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
            if item.canJoinLibrary, !model.music.isInLibrary(item) {
                Button("Add to Library", systemImage: "plus") { model.addToLibrary(item) }
                    .tint(.indigo)
            }
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            ItemArtwork(item: item, size: 120, cornerRadius: 6)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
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
            if item.canJoinLibrary, !item.isInLibrary {
                Image(systemName: model.music.isInLibrary(item) ? "checkmark.circle" : "cloud")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(model.music.isInLibrary(item) ? Text("Added to library") : Text("Not in library"))
            }
            SourceBadges(item: item)
        }
        .contentShape(Rectangle())
    }
}

/// Play now, next or later; start a mix; mark as favorite; keep a streaming item.
struct MediaActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        Button("Play", systemImage: "play") { model.play(item) }
        Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
        Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
        if item.mediaType.startsRadio {
            Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { model.startRadio(item) }
        }
        Divider()
        if model.music.isFavorite(item) {
            if item.libraryItemId != nil {
                Button("Remove from Favorites", systemImage: "heart.slash") { model.toggleFavorite(item) }
            }
        } else {
            Button("Add to Favorites", systemImage: "heart") { model.toggleFavorite(item) }
        }
        if item.canJoinLibrary, !model.music.isInLibrary(item) {
            Button("Add to Library", systemImage: "plus") { model.addToLibrary(item) }
        }
        if item.mediaType == .track {
            DownloadActions(item: item, podcast: nil)
        }
    }
}

extension MediaType {
    /// Kinds the server can build an endless mix from.
    var startsRadio: Bool {
        switch self {
        case .track, .album, .artist, .playlist: true
        default: false
        }
    }
}

extension MediaItem {
    /// Streaming results that the library can take in.
    var canJoinLibrary: Bool {
        switch mediaType {
        case .track, .album, .artist, .playlist, .radio, .audiobook, .podcast: !isInLibrary
        default: false
        }
    }
}

extension MediaType {
    /// Containers open a detail view instead of playing on tap.
    var opensAsCollection: Bool {
        switch self {
        case .artist, .album, .playlist, .podcast: true
        default: false
        }
    }
}

extension LibrarySection {
    var mediaType: MediaType {
        switch self {
        case .artists: .artist
        case .albums: .album
        case .tracks: .track
        case .playlists: .playlist
        case .radios: .radio
        case .audiobooks: .audiobook
        case .podcasts: .podcast
        }
    }
}
