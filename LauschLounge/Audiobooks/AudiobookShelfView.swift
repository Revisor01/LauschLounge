import SwiftUI
import LauschLoungeKit

/// Switches between all servers with books together and a single one when there is more than one.
struct BookSourceMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let books = model.books
        if books.sources.count > 1 {
            Menu {
                ForEach(books.sources) { source in
                    Button {
                        books.chosen = source.provider
                    } label: {
                        if books.source == source { Label(source.name, systemImage: "checkmark") } else { Text(source.name) }
                    }
                }
            } label: {
                if let provider = books.source?.provider {
                    SourceBadge(source: MediaSource(domain: provider), size: 24, filled: true)
                } else {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
            }
            .accessibilityLabel(Text("Source: \(books.source?.name ?? "")"))
        }
    }
}

/// The audiobook tab: an overview, the series and the whole shelf.
struct AudiobookShelfView: View {
    enum Section: String, CaseIterable {
        case home, series, all
    }

    @Environment(AppModel.self) private var model
    @AppStorage("audiobooks.section", store: ActiveProfile.defaults) private var sectionRaw = Section.home.rawValue
    @AppStorage("audiobooks.sort", store: ActiveProfile.defaults) private var sortRaw = ShelfSort.recent.rawValue
    @AppStorage("audiobooks.grid", store: ActiveProfile.defaults) private var asGrid = false
    @AppStorage("audiobooks.series.grid", store: ActiveProfile.defaults) private var seriesAsGrid = true
    @AppStorage(BookStore.seriesKeepKey, store: ActiveProfile.defaults) private var seriesKeepWeeks = 0
    @State private var filter: ShelfFilter = .all
    @State private var search = ""

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16, alignment: .top)] }

    private var section: Section { Section(rawValue: sectionRaw) ?? .home }
    private var sort: ShelfSort { ShelfSort(rawValue: sortRaw) ?? .recent }

    @State private var bookFilter = BookFilter()

    private var shown: [MediaItem] {
        let arranged = ListeningShelf.arrange(model.books.shownBooks, sort: sort, filter: filter, search: search, states: model.bookStates)
        guard bookFilter.isActive else { return arranged }
        let downloaded = Set(model.downloads.index.records.map(\.item.uri))
        return bookFilter.apply(arranged, downloaded: downloaded)
    }

    var body: some View {
        ScrollView {
            HStack(spacing: 10) {
                Picker("Show", selection: $sectionRaw) {
                    Text("Overview").tag(Section.home.rawValue)
                    Text("Series").tag(Section.series.rawValue)
                    Text("All Books").tag(Section.all.rawValue)
                }
                .pickerStyle(.segmented)
                BookSourceMenu()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            if !search.isEmpty, section != .series {
                allBooks
            } else {
                switch section {
                case .home: overview
                case .series: seriesGrid
                case .all: allBooks
                }
            }
        }
        .overlay { emptyState }
        .navigationTitle("Audiobooks")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    DownloadedBooksView()
                } label: {
                    Label("Downloaded", systemImage: "arrow.down.circle")
                }
            }
        }
        .searchable(text: $search, prompt: section == .series ? Text("Series") : Text("Title, author or narrator"))
        .task { await model.books.load() }
        .onAppear { Task { await model.books.refreshProgress() } }
        .refreshable { await model.books.load(force: true) }
    }

    // MARK: Overview

    private var overview: some View {
        let recent = Array(model.books.shownBooks.prefix(20))
        let nextInSeries = SeriesShelf.continuing(model.books.shownSeries, states: model.bookStates, hidden: model.books.hiddenSeries, lastHeard: model.bookLastHeard, keepWeeks: seriesKeepWeeks)
        return VStack(alignment: .leading, spacing: 20) {
            FinishedBooksCard()
            if !model.books.shownContinue.isEmpty {
                shelf("Continue Listening") {
                    ForEach(model.books.shownContinue) { ContinueCard(item: $0) }
                }
            }
            let downloaded = model.downloads.index.records.filter { $0.item.mediaType == .audiobook }.map(\.item)
            if !downloaded.isEmpty {
                shelf("Downloaded") {
                    ForEach(downloaded) { AudiobookCell(item: $0).frame(width: Appearance.shared.cover(150)) }
                }
            }
            if !recent.isEmpty {
                shelf("Recently Added") {
                    ForEach(recent) { AudiobookCell(item: $0).frame(width: Appearance.shared.cover(150)) }
                }
            }
            let mostHeard = model.books.shownMostHeard
            if !mostHeard.isEmpty {
                shelf("Most Heard") {
                    ForEach(mostHeard) { AudiobookCell(item: $0).frame(width: Appearance.shared.cover(150)) }
                }
            }
            if !nextInSeries.isEmpty {
                shelf("Continue Series") {
                    ForEach(nextInSeries) { book in
                        AudiobookCell(item: book, series: model.books.series(of: book))
                            .frame(width: Appearance.shared.cover(150))
                    }
                }
            }
        }
        .padding(.bottom)
    }

    private func shelf<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    content()
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: Series

    private var seriesGrid: some View {
        let query = SearchQuery(search)
        let shown = query.words.isEmpty ? model.books.shownSeries : model.books.shownSeries.filter { query.coversAll([$0.name]) }
        return VStack(spacing: 0) {
            if !model.books.shownSeries.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    Text("Series")
                        .font(.title3.weight(.semibold))
                    Text(verbatim: "\(shown.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    LayoutToggle(asGrid: $seriesAsGrid)
                }
                .padding(.horizontal)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            if seriesAsGrid {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(shown) { SeriesCell(series: $0) }
                }
                .padding(.horizontal)
                .padding(.bottom)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { series in
                        SeriesRow(series: series)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                        Divider().padding(.leading, 80)
                    }
                }
                .padding(.bottom)
            }
        }
    }

    // MARK: All books

    private var allBooks: some View {
        let shown = shown
        return VStack(spacing: 0) {
            if !model.books.shownBooks.isEmpty {
                shelfHeader(count: shown.count)
            }
            if asGrid {
                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(shown) { item in
                        AudiobookCell(item: item)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { item in
                        AudiobookRow(item: item)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                        Divider().padding(.leading, 80)
                    }
                }
                .padding(.bottom)
            }
            if model.books.shownBooks.isEmpty == false, shown.isEmpty {
                if search.isEmpty {
                    ContentUnavailableView("Nothing in this filter", systemImage: "line.3.horizontal.decrease.circle")
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
    }

    private func shelfHeader(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(filterTitle(filter))
                .font(.title3.weight(.semibold))
            Text(verbatim: "\(count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            Menu {
                Picker("Sort", selection: $sortRaw) {
                    Label("Recently Added", systemImage: "clock").tag(ShelfSort.recent.rawValue)
                    Label("Oldest First", systemImage: "clock.arrow.circlepath").tag(ShelfSort.oldest.rawValue)
                    Label("Title", systemImage: "textformat").tag(ShelfSort.title.rawValue)
                    Label("Author", systemImage: "person").tag(ShelfSort.author.rawValue)
                    Label("Shortest First", systemImage: "hourglass.bottomhalf.filled").tag(ShelfSort.shortest.rawValue)
                    Label("Longest First", systemImage: "hourglass.tophalf.filled").tag(ShelfSort.longest.rawValue)
                    Label("Progress", systemImage: "chart.bar.fill").tag(ShelfSort.progress.rawValue)
                }
                Picker("Show", selection: $filter) {
                    ForEach(ShelfFilter.allCases, id: \.self) { Text(filterTitle($0)).tag($0) }
                }
                Toggle("Downloaded Only", systemImage: "arrow.down.circle", isOn: $bookFilter.downloadedOnly)
                let languages = BookFilter.languages(model.books.shownBooks)
                if languages.count > 1 || bookFilter.language != nil {
                    Picker(selection: $bookFilter.language) {
                        Text("All Languages").tag(String?.none)
                        ForEach(languages, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                    } label: {
                        Label("Language", systemImage: "globe")
                    }
                    .pickerStyle(.menu)
                }
                let genres = BookFilter.genres(model.books.shownBooks)
                if !genres.isEmpty {
                    Picker(selection: $bookFilter.genre) {
                        Text("All Genres").tag(String?.none)
                        ForEach(genres, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                    } label: {
                        Label("Genre", systemImage: "tag")
                    }
                    .pickerStyle(.menu)
                }
            } label: {
                Image(systemName: filter == .all && !bookFilter.isActive ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .font(.title3)
            }
            .accessibilityLabel("Sort and Filter")
            LayoutToggle(asGrid: $asGrid)
        }
        .padding(.horizontal)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private func filterTitle(_ filter: ShelfFilter) -> LocalizedStringKey {
        switch filter {
        case .all: "All Audiobooks"
        case .inProgress: "In Progress"
        case .unplayed: "Not Started"
        case .finished: "Finished"
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if section == .series, search.isEmpty, model.books.shownSeries.isEmpty {
            if let failed = model.books.error {
                ContentUnavailableView {
                    Label("Could not load", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failed)
                } actions: {
                    Button("Try Again") { Task { await model.books.load(force: true) } }
                }
            } else if !model.books.loaded {
                ProgressView()
            } else {
                ContentUnavailableView("No series", systemImage: "books.vertical")
            }
        } else if section != .series, model.books.shownBooks.isEmpty, model.books.shownContinue.isEmpty {
            if let failed = model.books.error {
                ContentUnavailableView {
                    Label("Could not load", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failed)
                } actions: {
                    Button("Try Again") { Task { await model.books.load(force: true) } }
                }
            } else if !model.books.loaded {
                ProgressView()
            } else {
                ContentUnavailableView("No audiobooks yet", systemImage: "book.closed")
            }
        }
    }
}

/// A series on the grid: the first cover, the name and how many books it has.
struct SeriesCell: View {
    @Environment(AppModel.self) private var model
    let series: AudiobookSeries

    var body: some View {
        NavigationLink {
            SeriesDetailView(series: series)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let cover = series.cover {
                    ItemArtwork(item: cover, size: 400, cornerRadius: 10, showsSource: false)
                }
                CellCaption(title: Text(verbatim: series.name), subtitle: Text("\(series.books.count) books"))
            }
        }
        .buttonStyle(.plain)
        .contextMenu { SeriesHideButton(series: series) }
    }
}

/// A series in the list: the first cover, the name, how many books it has and how many are heard.
struct SeriesRow: View {
    @Environment(AppModel.self) private var model
    let series: AudiobookSeries

    var body: some View {
        let heard = SeriesShelf.heard(series, states: model.bookStates)
        NavigationLink {
            SeriesDetailView(series: series)
        } label: {
            HStack(spacing: 12) {
                if let cover = series.cover {
                    ItemArtwork(item: cover, size: 200, cornerRadius: 6, showsSource: false)
                        .frame(width: 56, height: 56)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: series.name)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if heard > 0 {
                        Text("\(heard) of \(series.books.count) heard")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(series.books.count) books")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { SeriesHideButton(series: series) }
    }
}

/// Switches a shelf between list and grid.
struct LayoutToggle: View {
    @Binding var asGrid: Bool

    var body: some View {
        Button {
            asGrid.toggle()
        } label: {
            Image(systemName: asGrid ? "list.bullet" : "square.grid.2x2")
                .font(.title3)
        }
        .accessibilityLabel(asGrid ? Text("Show as List") : Text("Show as Grid"))
    }
}

/// Takes a series out of "Continue Series", or brings it back.
struct SeriesHideButton: View {
    @Environment(AppModel.self) private var model
    let series: AudiobookSeries

    var body: some View {
        if model.books.hiddenSeries.contains(series.id) {
            Button("Show in Continue Series", systemImage: "eye") {
                Task { await model.books.setHidden(series, false) }
            }
        } else {
            Button("Hide from Continue Series", systemImage: "eye.slash") {
                Task { await model.books.setHidden(series, true) }
            }
        }
    }
}

/// The books of a series in order, each with its state and a play button.
struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("audiobooks.seriesBooks.grid", store: ActiveProfile.defaults) private var asGrid = false
    let series: AudiobookSeries

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16, alignment: .top)] }

    var body: some View {
        let next = SeriesShelf.continuing([series], states: model.bookStates).first
        Group {
            if asGrid {
                ScrollView {
                    if let next {
                        Button {
                            model.play(next)
                        } label: {
                            Label("Continue with \(next.bookTitle)", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 12)
                    }
                    playSeriesButton
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.bottom, 12)
                    LazyVGrid(columns: columns, spacing: 20) {
                        ForEach(series.books) { AudiobookCell(item: $0) }
                    }
                    .padding(.horizontal)
                    .padding(.bottom)
                }
            } else {
                list(next: next)
            }
        }
        .navigationTitle(series.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LayoutToggle(asGrid: $asGrid)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis.circle") {
                    Toggle("Show in Continue Series", systemImage: "rectangle.stack", isOn: Binding {
                        !model.books.hiddenSeries.contains(series.id)
                    } set: { shown in
                        Task { await model.books.setHidden(series, !shown) }
                    })
                }
            }
        }
    }

    /// The whole series in a row only when asked for; a single book never pulls the next one along.
    @ViewBuilder private var playSeriesButton: some View {
        if !SeriesShelf.playRow(series, states: model.bookStates).isEmpty {
            Button("Play Series", systemImage: "play.square.stack") { model.playSeries(series) }
        }
    }

    private func list(next: MediaItem?) -> some View {
        List {
            if let next {
                Section {
                    Button {
                        model.play(next)
                    } label: {
                        Label("Continue with \(next.bookTitle)", systemImage: "play.fill")
                            .font(.headline)
                    }
                }
            }
            Section { playSeriesButton }
            Section {
                ForEach(series.books) { book in
                    let state = model.listeningState(of: book)
                    NavigationLink {
                        AudiobookDetailView(item: book)
                    } label: {
                        HStack(spacing: 12) {
                            ItemArtwork(item: book, size: 200, cornerRadius: 6, showsSource: false)
                                .frame(width: 52, height: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(book.bookTitle)
                                    .foregroundStyle(state.isFinished ? .secondary : .primary)
                                    .lineLimit(2)
                                if !book.authors.isEmpty {
                                    Text(book.authors.joined(separator: ", "))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            ProgressRing(state: state)
                        }
                    }
                    .contextMenu {
                        Button("Play", systemImage: "play") { model.play(book) }
                        Button("Add to Queue", systemImage: "text.append") { model.play(book, option: .add) }
                        PlayedToggle(item: book, finishedWording: true)
                    }
                }
            }
        }
    }
}

/// A book in the list: cover, title, author, how long it is or how much is left, and its progress.
struct AudiobookRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let state = model.listeningState(of: item)
        NavigationLink {
            AudiobookDetailView(item: item)
        } label: {
            HStack(spacing: 12) {
                ItemArtwork(item: item, size: 200, cornerRadius: 6, showsSource: false)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(state.isFinished ? .secondary : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !item.authors.isEmpty {
                        Text(item.authors.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if state.isFinished {
                        HeardLabel(count: model.history.entry(for: item.uri)?.finishes ?? 0).font(.caption.weight(.semibold))
                    } else if state.isInProgress, let left = model.remainingSeconds(of: item) {
                        Text("\(formatSpan(left)) left").font(.caption).foregroundStyle(.secondary)
                    } else if let duration = item.duration, duration > 0 {
                        Text(verbatim: formatSpan(duration)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                ProgressRing(state: state)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play", systemImage: "play") { model.play(item) }
            Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
            PlayedToggle(item: item, finishedWording: true)
        }
    }
}

/// A book on the shelf: cover, progress, title and author.
struct AudiobookCell: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// The series it stands for on the "Continue Series" shelf, so it can be taken off there.
    var series: AudiobookSeries?

    var body: some View {
        NavigationLink {
            AudiobookDetailView(item: item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ItemArtwork(item: item, size: 400, cornerRadius: 10, showsSource: false)
                CellCaption(title: Text(verbatim: item.name), subtitle: Text(verbatim: item.authors.joined(separator: ", ")))
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play", systemImage: "play") { model.play(item) }
            Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
            PlayedToggle(item: item, finishedWording: true)
            if let series { SeriesHideButton(series: series) }
        }
    }
}

