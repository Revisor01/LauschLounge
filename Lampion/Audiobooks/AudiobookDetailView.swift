import SwiftUI
import LampionKit

/// One audiobook: cover with progress, title and people, the play button, short facts, description and chapters.
struct AudiobookDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var full: MediaItem?
    @State private var glow = Theme.glow
    @AppStorage("audiobooks.chapters.open") private var chaptersOpen = false

    private var book: MediaItem { full ?? item }

    var body: some View {
        let book = book
        let chapters = book.details.chapters
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(book)
                facts(book)
                if let description = book.details.description {
                    ExpandableNotes(text: ShowNotes.attributed(description), collapsedLines: 3)
                }
                if !chapters.isEmpty {
                    let current = currentIndex(in: chapters, of: book)
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            withAnimation(.snappy) { chaptersOpen.toggle() }
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(chapters.count) Chapters")
                                        .font(.title3.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if !chaptersOpen, let current, chapters.indices.contains(current) {
                                        let name = chapters[current].name
                                        Text(name.isEmpty ? String(localized: "Chapter \(current + 1)") : name)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .rotationEffect(.degrees(chaptersOpen ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(chaptersOpen ? Text("Expanded") : Text("Collapsed"))
                        if chaptersOpen {
                            LazyVStack(spacing: 0) {
                                ChapterRows(
                                    chapters: chapters,
                                    currentIndex: current,
                                    duration: book.duration,
                                    rowPadding: 10
                                ) { model.playChapter($0, of: book) }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
                ItemHistorySection(events: history(of: book))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle(book.bookTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Play Next", systemImage: "text.insert") { model.play(book, option: .next) }
                    Button("Add to Queue", systemImage: "text.append") { model.play(book, option: .add) }
                }
            }
        }
        .task {
            if let loaded = try? await model.books.book(item).item { full = loaded }
        }
    }

    /// Added, started and finished as the server knows it, every listening on another player, and what this iPhone recorded.
    private func history(of book: MediaItem) -> [HistoryEvent] {
        let sessions = model.books.sessions(of: book).map { session in
            HistoryEvent(date: session.startedAt, symbol: "headphones", text: Text("Listened \(formatSpan(session.listened))"))
        }
        let marks = model.books.milestones[book.itemId]
        var server: [HistoryEvent] = []
        if let started = marks?.started { server.append(HistoryEvent(date: started, symbol: "play.circle", text: Text("Started"))) }
        if let finished = marks?.finished { server.append(HistoryEvent(date: finished, symbol: "checkmark.circle", text: Text("Heard to the end"))) }
        // The server's dates stand for the same moments this iPhone recorded, so those are not shown twice.
        let own = HistoryEvent.onThisPhone(model.ownHistoryEntry(for: book.uri)).filter { event in
            !server.contains { $0.symbol == event.symbol && abs($0.date.timeIntervalSince(event.date)) < 15 * 60 }
        }
        return HistoryEvent.added(book.details.added) + server + sessions + own
    }

    /// "Heard on 3 Dec 2026 · 2×": when, from the server or this iPhone, and how often.
    private func heardLine(of book: MediaItem) -> Text? {
        let entry = model.history.entry(for: book.uri)
        let finishes = entry?.finishes ?? 0
        let times = String(finishes)
        guard let date = model.books.milestones[book.itemId]?.finished ?? entry?.lastFinished else {
            if finishes > 1 { return Text("Heard \(times)×") }
            return Text("Heard")
        }
        let day = formatDay(date)
        if finishes > 1 { return Text("Heard on \(day) · \(times)×") }
        return Text("Heard on \(day)")
    }

    private func currentIndex(in chapters: [Chapter], of book: MediaItem) -> Int? {
        if model.isCurrent(book) { return chapters.index(at: model.position) }
        let state = model.playState(for: book)
        guard state.fullyPlayed != true, let resume = state.resumePositionMs, resume > 0 else { return nil }
        return chapters.index(at: Double(resume) / 1000)
    }

    private func header(_ book: MediaItem) -> some View {
        let state = model.listeningState(of: book)
        return VStack(spacing: 14) {
            ArtworkView(
                url: book.thumb.flatMap { model.imageURL(for: $0, size: 600) },
                mediaType: .audiobook, cornerRadius: 12
            ) { glow = $0 }
                .frame(maxWidth: 220)
                .shadow(color: glow.opacity(0.45), radius: 24, y: 8)
                .overlay(alignment: .topTrailing) { ProgressBadge(state: state).padding(8) }
            VStack(spacing: 4) {
                Text(book.bookTitle)
                    .font(.system(.title2, design: .serif).weight(.bold))
                    .multilineTextAlignment(.center)
                if !book.authors.isEmpty {
                    let authors = book.authors.joined(separator: ", ")
                    Text("By \(authors)")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if !book.narrators.isEmpty {
                    let narrators = book.narrators.joined(separator: ", ")
                    Text("Read by \(narrators)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
                if state.isFinished, let line = heardLine(of: book) {
                    Label {
                        line
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                }
            }
            SpokenActionRow(item: book, podcast: nil, showsTime: true, finishedWording: true)
            if case .inProgress(let fraction) = state {
                ProgressView(value: fraction).tint(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Short facts as a row of small tiles; series and genres open their books.
    private func facts(_ book: MediaItem) -> some View {
        let series = model.books.series.first { $0.books.contains { $0.uri == book.uri } }
        let heard = model.history.entry(for: book.uri)
        return FactRow {
            if let series {
                NavigationLink {
                    SeriesDetailView(series: series)
                } label: {
                    FactTile(label: "Book Series", value: series.name, link: true)
                }
                .buttonStyle(.plain)
            }
            let genres = book.details.genres
            if !genres.isEmpty {
                NavigationLink {
                    if genres.count == 1 { GenreBooksView(genre: genres[0]) } else { GenreListView(genres: genres) }
                } label: {
                    FactTile(label: genres.count == 1 ? "Genre" : "Genres", value: genres.joined(separator: ", "), link: true)
                }
                .buttonStyle(.plain)
            }
            if let duration = book.duration, duration > 0 { FactTile(label: "Duration", value: formatSpan(duration)) }
            if let bytes = book.details.bytes ?? model.downloads.record(for: book)?.bytes, bytes > 0 {
                FactTile(label: "Size", value: formatBytes(bytes))
            }
            if let heard {
                FactTile(label: "Last Played", value: formatDay(heard.lastPlayed))
                if heard.plays > 1 { FactTile(label: "Started", value: "\(heard.plays)×") }
            }
            let listened = model.books.sessions(of: book).reduce(0) { $0 + $1.listened }
            if listened >= 60 { FactTile(label: "Listened", value: formatSpan(listened)) }
            if let added = book.details.added { FactTile(label: "Added", value: formatDay(added)) }
            if let released = book.released { FactTile(label: "Released", value: released.formatted(.dateTime.year())) }
            if let publisher = book.publisher { FactTile(label: "Publisher", value: publisher) }
        }
    }
}

/// How far the book got, on the cover: a percentage while listening, a check once finished.
private struct ProgressBadge: View {
    let state: ListeningState

    var body: some View {
        switch state {
        case .inProgress(let fraction):
            Text(verbatim: "\(Int((fraction * 100).rounded())) %")
                .font(.caption.weight(.semibold).monospacedDigit())
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())
                .accessibilityLabel(Text("\(Int((fraction * 100).rounded())) percent played"))
        case .finished:
            Label("Heard", systemImage: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.accent, in: Capsule())
        case .unplayed:
            EmptyView()
        }
    }
}

/// Several genres of a book, each opening its books.
struct GenreListView: View {
    let genres: [String]

    var body: some View {
        List(genres, id: \.self) { genre in
            NavigationLink(genre) { GenreBooksView(genre: genre) }
        }
        .navigationTitle("Genres")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The books of one genre, newest first.
struct GenreBooksView: View {
    @Environment(AppModel.self) private var model
    let genre: String

    var body: some View {
        let books = model.books.books.filter { $0.details.genres.contains(genre) }
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(books) { AudiobookRow(item: $0) }
            }
            .padding()
        }
        .navigationTitle(genre)
        .navigationBarTitleDisplayMode(.inline)
    }
}
