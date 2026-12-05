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
    /// What the server finds for the filter beyond the loaded pages.
    private(set) var found: [MediaItem] = []
    private(set) var searching = false
    @ObservationIgnored private var next: String?
    @ObservationIgnored private let cache: DiskCache?
    @ObservationIgnored private var checked = false
    private var cacheKey: String { "list.\(source.id).\(section.rawValue)" }

    private struct Stored: Codable {
        let items: [MediaItem]
        let next: String?
    }

    init(section: MusicSection, source: MusicSource, cache: DiskCache? = nil) {
        self.section = section
        self.source = source
        self.cache = cache
        if let stored = cache?.load(Stored.self, key: "list.\(source.id).\(section.rawValue)") {
            items = stored.items
            next = stored.next
            hasLoaded = !stored.items.isEmpty
        }
    }

    /// The loaded entries narrowed by the filter, then what the server found among the rest.
    var shown: [MediaItem] {
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return items }
        var shown = items.filter { $0.name.localizedStandardContains(needle) || $0.subtitle.localizedStandardContains(needle) }
        shown.appendNew(found)
        return source.kind == .all ? SourceMerge.combined(shown) : shown
    }

    /// Asks the server too, since the loaded pages hold only part of a large library.
    func search(_ library: MusicLibrary) async {
        found = []
        let needle = filter.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { return }
        // Waits for a pause in typing, so not every letter becomes a request.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        let result = await library.search(needle, in: source.kind)
        guard !Task.isCancelled else { return }
        found = switch section {
        case .albums: result.albums
        case .artists: result.artists
        case .playlists: result.playlists
        case .home: []
        }
    }

    var canLoadMore: Bool { hasLoaded && next != nil }

    /// A stored list shows at once; its first page is checked once per launch and the rest kept while that matches.
    func loadIfNeeded(_ library: MusicLibrary) async {
        guard !checked || (items.isEmpty && failed != nil) else { return }
        await reload(library)
    }

    /// `all` drops the stored rest, as on pull to refresh.
    func reload(_ library: MusicLibrary, all: Bool = false) async {
        do {
            let page = try await library.page(section, source: source, after: nil)
            checked = true
            if all || !StoredList.stillValid(items, firstPage: page.items) {
                items = merged(page.items)
                next = page.next
            }
            hasLoaded = true
            failed = nil
            store()
        } catch {
            failed = MusicLibrary.message(error)
        }
    }

    /// All sources together list one server after the other; an album that a later one has too joins the first.
    private func merged(_ list: [MediaItem]) -> [MediaItem] {
        source.kind == .all ? SourceMerge.combined(list) : list
    }

    private func store() {
        cache?.save(Stored(items: items, next: next), key: cacheKey)
    }

    func loadMore(_ library: MusicLibrary) async {
        guard !loading, let cursor = next else { return }
        loading = true
        defer { loading = false }
        do {
            let page = try await library.page(section, source: source, after: cursor)
            let fresh = page.items.filter { new in !items.contains { $0.uri == new.uri } }
            items = merged(items + fresh)
            next = page.next
            failed = nil
            store()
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
        let pager = LibraryPager(section: section, source: source, cache: cache)
        pagers[key] = pager
        return pager
    }
}

/// A plain list for artists and playlists.
struct LibraryList: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager
    var header: AnyView?

    var body: some View {
        @Bindable var pager = pager
        List {
            if let header {
                header
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            ForEach(pager.shown) { item in
                MediaRow(item: item)
                    .onAppear { if item == pager.items.last { Task { await pager.loadMore(model.music) } } }
            }
            if pager.loading { ProgressView().frame(maxWidth: .infinity) }
        }
        .listStyle(.plain)
        .overlay { LibraryState(pager: pager) }
        .searchable(text: $pager.filter, prompt: Text("Filter"))
        .task(id: pager.filter) { await pager.search(model.music) }
        .task(id: pager.source) { await pager.loadIfNeeded(model.music) }
        .refreshable { await pager.reload(model.music, all: true) }
    }
}

/// Covers in a grid, for albums.
struct LibraryGrid: View {
    @Environment(AppModel.self) private var model
    let pager: LibraryPager
    var header: AnyView?

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16, alignment: .top)] }

    var body: some View {
        @Bindable var pager = pager
        ScrollView {
            if let header {
                header
                    .padding(.horizontal)
                    .padding(.vertical, 8)
            }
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
        .task(id: pager.filter) { await pager.search(model.music) }
        .task(id: pager.source) { await pager.loadIfNeeded(model.music) }
        .refreshable { await pager.reload(model.music, all: true) }
    }
}

/// Empty, loading and error states of a library view.
private struct LibraryState: View {
    let pager: LibraryPager

    var body: some View {
        if pager.shown.isEmpty {
            if let failed = pager.failed, !pager.loading {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !pager.hasLoaded || pager.loading || pager.searching {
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
        .overlay(alignment: .topLeading) {
            // On the cover's lower corner; the cover is as wide as the cell and square.
            if item.mediaType == .album || item.mediaType == .playlist {
                GeometryReader { proxy in
                    CoverPlayButton(isPlaying: model.isPlaying(collection: item), name: item.name) {
                        if model.isCurrent(collection: item) { model.transport(.playPause) } else { Task { await model.playWhole(item) } }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.width, alignment: .bottomTrailing)
                }
            }
        }
        .contextMenu { MediaActions(item: item) }
    }

    private var label: some View {
        VStack(alignment: item.mediaType == .artist ? .center : .leading, spacing: 6) {
            ItemArtwork(item: item, size: 400, cornerRadius: 10, showsSource: showsSource)
            // Two lines kept for every title, so one-line names do not leave their cover a different size.
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(item.mediaType == .artist ? .center : .leading)
            Text(verbatim: caption ?? item.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1, reservesSpace: true)
        }
        .contentShape(Rectangle())
    }
}

/// One row; containers open, playable items play.
struct MediaRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// In results from several servers, each server that has it.
    var showsSources = false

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
                    .labelStyle(.iconOnly)
            }
        }
        .swipeActions(edge: .trailing) {
            if item.canQueue {
                Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
                    .labelStyle(.iconOnly)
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
            if showsSources { SourceBadges(item: item, size: 18, filled: true) }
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
        if model.canRate(item) {
            RatingMenu(item: item)
        }
    }
}

/// One to five stars, as Plex keeps them for the track.
struct RatingMenu: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let stars = model.rating(of: item).map { Int(($0 / 2).rounded()) }
        Menu {
            ForEach((1...5).reversed(), id: \.self) { count in
                Button {
                    model.rate(item, stars: count)
                } label: {
                    if stars == count {
                        Label { Text(verbatim: String(repeating: "★", count: count)) } icon: { Image(systemName: "checkmark") }
                    } else {
                        Text(verbatim: String(repeating: "★", count: count))
                    }
                }
            }
            if stars != nil {
                Button("Remove Rating", systemImage: "star.slash", role: .destructive) { model.rate(item, stars: nil) }
            }
        } label: {
            Label("Rate", systemImage: stars == nil ? "star" : "star.fill")
        }
    }
}

extension MediaItem {
    /// A station has no end to queue after.
    var canQueue: Bool { !mediaType.opensAsCollection && mediaType != .radio }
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
