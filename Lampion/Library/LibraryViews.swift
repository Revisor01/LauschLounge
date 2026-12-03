import SwiftUI
import LampionKit

/// Music tab: one library section at a time.
struct MusicView: View {
    @State private var section: LibrarySection = .albums

    var body: some View {
        LibraryList(section: section)
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Section", selection: $section) {
                    Text("Albums").tag(LibrarySection.albums)
                    Text("Artists").tag(LibrarySection.artists)
                    Text("Playlists").tag(LibrarySection.playlists)
                    Text("Tracks").tag(LibrarySection.tracks)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .navigationTitle("Music")
    }
}

/// Audiobooks: what is in progress first, then the shelf.
struct AudiobooksView: View {
    var body: some View {
        LibraryGrid(section: .audiobooks, showsInProgress: true)
            .navigationTitle("Audiobooks")
    }
}

/// Podcasts list.
struct PodcastsView: View {
    var body: some View {
        LibraryList(section: .podcasts)
            .navigationTitle("Podcasts")
    }
}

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
    private var loadedFilter: String?
    private let pageSize = 100

    init(section: LibrarySection) {
        self.section = section
    }

    /// Loads the first page only when nothing for the current filter is shown yet.
    func loadIfNeeded(client: MAClient?) async {
        guard loadedFilter != filter || (items.isEmpty && failed != nil) else { return }
        await reload(client: client)
    }

    func reload(client: MAClient?) async {
        guard let client else { return }
        let wanted = filter
        do {
            let page = try await client.library(section, search: wanted, limit: pageSize, offset: 0)
            guard wanted == filter else { return }
            items = page
            finished = page.count < pageSize
            loadedFilter = wanted
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }

    func loadMore(client: MAClient?) async {
        guard let client, !loading, !finished else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await client.library(section, search: filter, limit: pageSize, offset: items.count)
            items.append(contentsOf: page.filter { new in !items.contains { $0.uri == new.uri } })
            finished = page.count < pageSize
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }
}

/// A plain list for artists, albums, playlists, tracks, podcasts and radio.
struct LibraryList: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection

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
        .task(id: TaskKey(section: section, filter: pager.filter, connected: model.client != nil)) {
            if !pager.filter.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await pager.loadIfNeeded(client: model.client)
        }
        .refreshable { await pager.reload(client: model.client) }
    }
}

/// Covers in a grid, for audiobooks.
struct LibraryGrid: View {
    @Environment(AppModel.self) private var model
    let section: LibrarySection
    var showsInProgress = false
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
                    CoverCell(item: item)
                        .onAppear {
                            if item == pager.items.last { Task { await pager.loadMore(client: model.client) } }
                        }
                }
            }
            .padding()
        }
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, prompt: Text("Filter"))
        .task(id: TaskKey(section: section, filter: pager.filter, connected: model.client != nil)) {
            if !pager.filter.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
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
}

/// Empty, loading and error states of a library view.
private struct LibraryState: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager

    var body: some View {
        if pager.items.isEmpty {
            if pager.loading || model.client == nil {
                ProgressView()
            } else if let failed = pager.failed {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !pager.filter.isEmpty {
                ContentUnavailableView.search(text: pager.filter)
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

/// A cover with title and progress.
struct CoverCell: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        Button {
            model.play(item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ItemArtwork(item: item, size: 400, cornerRadius: 10)
                    .overlay(alignment: .bottom) {
                        if let progress = item.progress {
                            ProgressView(value: progress)
                                .tint(Theme.accent)
                                .padding(8)
                        }
                    }
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .contextMenu { MediaActions(item: item) }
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
            SourceDot(provider: item.provider)
        }
        .contentShape(Rectangle())
    }
}

/// Play now, next or later.
struct MediaActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        Button("Play", systemImage: "play") { model.play(item) }
        Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
        Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
        if item.favorite != true {
            Button("Add to Favorites", systemImage: "heart") {
                model.perform { try await $0.addFavorite(item) }
            }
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
