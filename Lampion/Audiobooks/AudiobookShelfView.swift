import SwiftUI
import LampionKit

/// The audiobook tab: an overview, the series and the whole shelf.
struct AudiobookShelfView: View {
    enum Section: String, CaseIterable {
        case home, series, all
    }

    @Environment(AppModel.self) private var model
    @AppStorage("audiobooks.section") private var sectionRaw = Section.home.rawValue
    @AppStorage("audiobooks.sort") private var sortRaw = ShelfSort.recent.rawValue
    @AppStorage("audiobooks.grid") private var asGrid = false
    @State private var filter: ShelfFilter = .all
    @State private var search = ""

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16, alignment: .top)] }

    private var section: Section { Section(rawValue: sectionRaw) ?? .home }
    private var sort: ShelfSort { ShelfSort(rawValue: sortRaw) ?? .recent }

    private var shown: [MediaItem] {
        ListeningShelf.arrange(model.books.books, sort: sort, filter: filter, search: search, states: model.bookStates)
    }

    var body: some View {
        ScrollView {
            Picker("Show", selection: $sectionRaw) {
                Text("Overview").tag(Section.home.rawValue)
                Text("Series").tag(Section.series.rawValue)
                Text("All Books").tag(Section.all.rawValue)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)
            syncStatus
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
        .searchable(text: $search, prompt: section == .series ? Text("Series") : Text("Title, author or narrator"))
        .task { await model.books.load() }
        .onAppear { Task { await model.books.refreshProgress() } }
        .refreshable { await model.books.load(force: true) }
    }

    // MARK: Overview

    private var overview: some View {
        let recent = Array(model.books.books.prefix(20))
        let nextInSeries = SeriesShelf.continuing(model.books.series, states: model.bookStates, hidden: model.books.hiddenSeries)
        return VStack(alignment: .leading, spacing: 20) {
            if !model.books.continueListening.isEmpty {
                shelf("Continue Listening") {
                    ForEach(model.books.continueListening) { ContinueCard(item: $0) }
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
            let mostHeard = model.books.mostHeard
            if !mostHeard.isEmpty {
                shelf("Most Heard") {
                    ForEach(mostHeard) { AudiobookCell(item: $0).frame(width: Appearance.shared.cover(150)) }
                }
            }
            if !nextInSeries.isEmpty {
                shelf("Continue Series") {
                    ForEach(nextInSeries) { book in
                        AudiobookCell(item: book)
                            .frame(width: Appearance.shared.cover(150))
                            .contextMenu {
                                if let series = model.books.series(of: book) {
                                    Button("Hide from Continue Series", systemImage: "eye.slash") {
                                        Task { await model.books.setHidden(series, true) }
                                    }
                                }
                            }
                    }
                }
            }
        }
        .padding(.bottom)
    }

    /// What is loading right now, with how far it got; a short note when series stayed out.
    @ViewBuilder
    private var syncStatus: some View {
        Group {
            if model.books.loading, model.books.loaded {
                SyncProgressRow(title: "Loading audiobooks…", progress: nil)
            }
            else if let progress = model.books.detailsProgress {
                SyncProgressRow(title: "Saving chapters on this iPhone…", progress: progress)
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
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
        let needle = search.trimmingCharacters(in: .whitespaces)
        let shown = needle.isEmpty ? model.books.series : model.books.series.filter { $0.name.localizedStandardContains(needle) }
        return LazyVGrid(columns: columns, spacing: 20) {
            ForEach(shown) { SeriesCell(series: $0) }
        }
        .padding(.horizontal)
        .padding(.bottom)
    }

    // MARK: All books

    private var allBooks: some View {
        let shown = shown
        return VStack(spacing: 0) {
            if !model.books.books.isEmpty {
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
            if model.books.books.isEmpty == false, shown.isEmpty {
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
            } label: {
                Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .font(.title3)
            }
            .accessibilityLabel("Sort and Filter")
            Button {
                asGrid.toggle()
            } label: {
                Image(systemName: asGrid ? "list.bullet" : "square.grid.2x2")
                    .font(.title3)
            }
            .accessibilityLabel(asGrid ? Text("Show as List") : Text("Show as Grid"))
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
        if section == .series, search.isEmpty, model.books.series.isEmpty {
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
        } else if section != .series, model.books.books.isEmpty, model.books.continueListening.isEmpty {
            if let failed = model.books.error {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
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
    let series: AudiobookSeries

    var body: some View {
        NavigationLink {
            SeriesDetailView(series: series)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let cover = series.cover {
                    ItemArtwork(item: cover, size: 400, cornerRadius: 10)
                }
                Text(series.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(series.books.count) books")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// The books of a series in order, each with its state and a play button.
struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    let series: AudiobookSeries

    var body: some View {
        let next = SeriesShelf.continuing([series], states: model.bookStates).first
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
            Section {
                ForEach(series.books) { book in
                    let state = model.listeningState(of: book)
                    NavigationLink {
                        AudiobookDetailView(item: book)
                    } label: {
                        HStack(spacing: 12) {
                            ItemArtwork(item: book, size: 200, cornerRadius: 6)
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
        .navigationTitle(series.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
                ItemArtwork(item: item, size: 200, cornerRadius: 6)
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

    var body: some View {
        let state = model.listeningState(of: item)
        NavigationLink {
            AudiobookDetailView(item: item)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ItemArtwork(item: item, size: 400, cornerRadius: 10)
                    .overlay(alignment: .bottom) {
                        if case .inProgress(let fraction) = state {
                            ProgressView(value: fraction)
                                .tint(Theme.accent)
                                .padding(8)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if state.isFinished {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Theme.accent)
                                .padding(6)
                                .accessibilityLabel("Finished")
                        }
                    }
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.authors.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Play", systemImage: "play") { model.play(item) }
            Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
            PlayedToggle(item: item, finishedWording: true)
        }
    }
}

/// A started book: one tap on the button resumes, the cover opens the details.
private struct ContinueCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink {
                AudiobookDetailView(item: item)
            } label: {
                ItemArtwork(item: item, size: 400, cornerRadius: 10)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottomTrailing) {
                Button {
                    if model.isCurrent(item) { model.transport(.playPause) } else { model.play(item) }
                } label: {
                    Image(systemName: model.isCurrent(item) && model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Theme.accent, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .padding(8)
                .accessibilityLabel(Text("Resume \(item.name)"))
            }
            if case .inProgress(let fraction) = model.listeningState(of: item) {
                ProgressView(value: fraction).tint(Theme.accent)
            }
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            if let left = model.remainingSeconds(of: item) {
                Text("\(formatSpan(left)) left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Appearance.shared.cover(170))
    }
}
