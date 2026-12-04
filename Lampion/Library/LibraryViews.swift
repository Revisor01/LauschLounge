import SwiftUI
import LampionKit

/// Pages through one list of one music source.
@MainActor
@Observable
final class LibraryPager {
    let section: MusicSection
    let source: MusicSource
    private(set) var items: [MediaItem] = []
    private(set) var loading = false
    private(set) var hasLoaded = false
    private(set) var failed: String?
    var filter = ""
    @ObservationIgnored private var next: String?

    init(section: MusicSection, source: MusicSource) {
        self.section = section
        self.source = source
    }

    /// The loaded entries narrowed by the filter; the filter looks only at what has arrived.
    var shown: [MediaItem] {
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return items }
        return items.filter { $0.name.localizedStandardContains(needle) || $0.subtitle.localizedStandardContains(needle) }
    }

    var canLoadMore: Bool { hasLoaded && next != nil }

    func loadIfNeeded(_ library: MusicLibrary) async {
        guard !hasLoaded || (items.isEmpty && failed != nil) else { return }
        await reload(library)
    }

    func reload(_ library: MusicLibrary) async {
        next = nil
        do {
            let page = try await library.page(section, source: source, after: nil)
            items = page.items
            next = page.next
            hasLoaded = true
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
    }

    func loadMore(_ library: MusicLibrary) async {
        guard !loading, let cursor = next else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await library.page(section, source: source, after: cursor)
            let fresh = page.items.filter { new in !items.contains { $0.uri == new.uri } }
            items += fresh
            next = page.next
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
    }
}

extension MusicLibrary {
    /// Lists stay while the tab changes, so going back keeps the place.
    func pager(_ section: MusicSection, _ source: MusicSource) -> LibraryPager {
        let key = "\(source.id).\(section.rawValue)"
        if let known = pagers[key] { return known }
        let pager = LibraryPager(section: section, source: source)
        pagers[key] = pager
        return pager
    }
}

/// A plain list for artists and playlists.
struct LibraryList: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager

    var body: some View {
        @Bindable var pager = pager
        List {
            ForEach(pager.shown) { item in
                MediaRow(item: item)
                    .onAppear { if item == pager.items.last { Task { await pager.loadMore(model.music) } } }
            }
            if pager.loading { ProgressView().frame(maxWidth: .infinity) }
        }
        .listStyle(.plain)
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: Text("Filter"))
        .task(id: pager.source) { await pager.loadIfNeeded(model.music) }
        .refreshable { await pager.reload(model.music) }
    }
}

/// Covers in a grid, for albums.
struct LibraryGrid: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16)] }

    var body: some View {
        @Bindable var pager = pager
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(pager.shown) { item in
                    CoverCell(item: item, showsSource: pager.source.kind == .all)
                        .onAppear { if item == pager.items.last { Task { await pager.loadMore(model.music) } } }
                }
            }
            .padding()
            if pager.loading { ProgressView().padding() }
        }
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, prompt: Text("Filter"))
        .task(id: pager.source) { await pager.loadIfNeeded(model.music) }
        .refreshable { await pager.reload(model.music) }
    }
}

/// Empty, loading and error states of a library view.
private struct LibraryState: View {
    let pager: LibraryPager

    var body: some View {
        if pager.shown.isEmpty {
            if let failed = pager.failed, !pager.loading {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !pager.hasLoaded || pager.loading {
                ProgressView()
            } else if !pager.filter.isEmpty {
                ContentUnavailableView.search(text: pager.filter)
            } else {
                ContentUnavailableView("Nothing here yet", systemImage: "music.note.list")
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
            if !(caption ?? item.subtitle).isEmpty {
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
            if item.canQueue {
                Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
                    .tint(Theme.accent)
            }
        }
        .swipeActions(edge: .trailing) {
            if item.canQueue {
                Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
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
                let line = item.mediaType == .playlist ? (item.publisher ?? "") : item.subtitle
                if !line.isEmpty {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            SourceBadges(item: item)
        }
        .contentShape(Rectangle())
    }
}

/// Play now, next or later; load onto the iPhone.
struct MediaActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        if item.mediaType.opensAsCollection {
            NavigationLink(value: item) { Label("Open", systemImage: "chevron.right") }
        } else {
            Button("Play", systemImage: "play") { model.play(item) }
        }
        if item.canQueue {
            Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
            Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
        }
        if item.mediaType == .track, model.canDownload(item) {
            DownloadActions(item: item, podcast: nil)
        }
    }
}

extension MediaItem {
    /// Spotify plays in its own app with its own queue, and a station has no end to queue after.
    var canQueue: Bool { provider != Spotify.provider && !mediaType.opensAsCollection && mediaType != .radio }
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
