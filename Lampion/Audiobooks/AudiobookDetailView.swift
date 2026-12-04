import SwiftUI
import LampionKit

/// One audiobook: cover, people, progress, description and chapters.
struct AudiobookDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var full: MediaItem?
    @State private var glow = Theme.glow

    private var book: MediaItem { full ?? item }

    var body: some View {
        let book = book
        let chapters = book.details.chapters
        List {
            Section {
                header(book)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                if let description = book.details.description {
                    ExpandableNotes(text: ShowNotes.attributed(description))
                        .listRowSeparator(.hidden)
                }
                facts(book)
                    .listRowSeparator(.hidden)
            }
            if !chapters.isEmpty {
                Section {
                    ChapterRows(
                        chapters: chapters,
                        currentIndex: currentIndex(in: chapters, of: book),
                        duration: book.duration
                    ) { model.playChapter($0, of: book) }
                } header: {
                    Text("\(chapters.count) Chapters")
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis.circle") {
                    PlayedToggle(item: book, finishedWording: true)
                    Button("Play Next", systemImage: "text.insert") { model.play(book, option: .next) }
                    Button("Add to Queue", systemImage: "text.append") { model.play(book, option: .add) }
                }
            }
        }
        .task(id: model.client != nil) {
            guard let client = model.client else { return }
            if let loaded = try? await client.item(uri: item.uri) {
                full = loaded
                model.forgetPlayStates(for: [loaded])
            }
        }
    }

    private func currentIndex(in chapters: [Chapter], of book: MediaItem) -> Int? {
        if model.isCurrent(book) { return chapters.index(at: model.currentQueue?.position() ?? 0) }
        let state = model.playState(for: book)
        guard state.fullyPlayed != true, let resume = state.resumePositionMs, resume > 0 else { return nil }
        return chapters.index(at: Double(resume) / 1000)
    }

    private func header(_ book: MediaItem) -> some View {
        VStack(spacing: 16) {
            ArtworkView(
                url: book.thumb.flatMap { model.address?.imageURL(for: $0, size: 600) },
                mediaType: .audiobook, cornerRadius: 12
            ) { glow = $0 }
                .frame(maxWidth: 260)
                .shadow(color: glow.opacity(0.45), radius: 28, y: 10)
            VStack(spacing: 4) {
                Text(book.name)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !book.authors.isEmpty {
                    Text(book.authors.joined(separator: ", "))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                if !book.narrators.isEmpty {
                    Text("Read by \(book.narrators.joined(separator: ", "))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            }
            ListeningProgress(item: book)
            SpokenPlayButton(item: book)
            DownloadStatusRow(item: book, podcast: nil)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func facts(_ book: MediaItem) -> some View {
        let rows = factRows(book)
        if !rows.isEmpty {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
                ForEach(rows, id: \.value) { row in
                    GridRow {
                        Text(row.label).foregroundStyle(.secondary)
                        Text(verbatim: row.value)
                    }
                }
            }
            .font(.footnote)
        }
    }

    private func factRows(_ book: MediaItem) -> [(label: LocalizedStringKey, value: String)] {
        var rows: [(label: LocalizedStringKey, value: String)] = []
        if let duration = book.duration, duration > 0 { rows.append(("Duration", formatSpan(duration))) }
        if let publisher = book.publisher { rows.append(("Publisher", publisher)) }
        if let released = book.released {
            rows.append(("Released", released.formatted(.dateTime.year())))
        }
        if !book.details.genres.isEmpty { rows.append(("Genres", book.details.genres.joined(separator: ", "))) }
        return rows
    }
}
