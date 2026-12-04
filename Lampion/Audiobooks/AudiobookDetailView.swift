import SwiftUI
import LampionKit

/// One audiobook: cover with progress, title and people, the play button, short facts, description and chapters.
struct AudiobookDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var full: MediaItem?
    @State private var glow = Theme.glow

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
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(chapters.count) Chapters")
                            .font(.title3.weight(.semibold))
                        LazyVStack(spacing: 0) {
                            ChapterRows(
                                chapters: chapters,
                                currentIndex: currentIndex(in: chapters, of: book),
                                duration: book.duration,
                                rowPadding: 10
                            ) { model.playChapter($0, of: book) }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .navigationTitle(book.bookTitle)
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
        .task {
            if let loaded = try? await model.books.book(item).item { full = loaded }
        }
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
                if !book.details.genres.isEmpty {
                    Text(verbatim: book.details.genres.joined(separator: " · "))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 2)
                }
            }
            SpokenPlayButton(item: book, showsTime: true)
            if case .inProgress(let fraction) = state {
                ProgressView(value: fraction).tint(Theme.accent)
            }
            DownloadStatusRow(item: book, podcast: nil)
        }
        .frame(maxWidth: .infinity)
    }

    /// Short facts as a row of small tiles; the series tile opens the series.
    @ViewBuilder
    private func facts(_ book: MediaItem) -> some View {
        let series = model.books.series.first { $0.books.contains { $0.uri == book.uri } }
        let tiles = factTiles(book)
        if series != nil || !tiles.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let series {
                        NavigationLink {
                            SeriesDetailView(series: series)
                        } label: {
                            FactTile(label: "Book Series", value: series.name, link: true)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(tiles, id: \.value) { FactTile(label: $0.label, value: $0.value) }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func factTiles(_ book: MediaItem) -> [(label: LocalizedStringKey, value: String)] {
        var tiles: [(label: LocalizedStringKey, value: String)] = []
        if let duration = book.duration, duration > 0 { tiles.append(("Duration", formatSpan(duration))) }
        if let released = book.released { tiles.append(("Released", released.formatted(.dateTime.year()))) }
        if let publisher = book.publisher { tiles.append(("Publisher", publisher)) }
        return tiles
    }
}

/// A small fact: label above, value below.
private struct FactTile: View {
    let label: LocalizedStringKey
    let value: String
    var link = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text(verbatim: value)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if link {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 220, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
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
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Theme.accent)
                .accessibilityLabel("Finished")
        case .unplayed:
            EmptyView()
        }
    }
}
