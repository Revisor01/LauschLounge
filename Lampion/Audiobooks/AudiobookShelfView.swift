import SwiftUI
import LampionKit

/// The audiobook tab: what is in progress first, then the shelf with sorting and filters.
struct AudiobookShelfView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("audiobooks.sort") private var sortRaw = ShelfSort.recent.rawValue
    @State private var filter: ShelfFilter = .all
    @State private var search = ""

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)]

    private var sort: ShelfSort { ShelfSort(rawValue: sortRaw) ?? .recent }

    private var shown: [MediaItem] {
        ListeningShelf.arrange(model.audiobooks, sort: sort, filter: filter, search: search, states: model.playStates)
    }

    var body: some View {
        let shown = shown
        ScrollView {
            if filter == .all, search.isEmpty, !model.continueListening.isEmpty {
                continueSection
            }
            if !model.audiobooks.isEmpty {
                shelfHeader(count: shown.count)
            }
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(shown) { item in
                    AudiobookCell(item: item)
                }
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .overlay { emptyState(shown: shown) }
        .navigationTitle("Audiobooks")
        .searchable(text: $search, prompt: Text("Title, author or narrator"))
        .task(id: model.client != nil) { await model.loadAudiobooks() }
        .onAppear { Task { await model.refreshContinueListening() } }
        .refreshable { await model.loadAudiobooks(force: true) }
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue Listening")
                .font(.title3.weight(.semibold))
                .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(model.continueListening) { item in
                        ContinueCard(item: item)
                    }
                }
                .padding(.horizontal)
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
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
                    Label("Title", systemImage: "textformat").tag(ShelfSort.title.rawValue)
                    Label("Author", systemImage: "person").tag(ShelfSort.author.rawValue)
                }
                Picker("Show", selection: $filter) {
                    ForEach(ShelfFilter.allCases, id: \.self) { Text(filterTitle($0)).tag($0) }
                }
            } label: {
                Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    .font(.title3)
            }
            .accessibilityLabel("Sort and Filter")
        }
        .padding(.horizontal)
        .padding(.top, 4)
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
    private func emptyState(shown: [MediaItem]) -> some View {
        if model.audiobooks.isEmpty {
            if let failed = model.audiobooksError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !model.audiobooksLoaded {
                ProgressView()
            } else {
                ContentUnavailableView(
                    "No audiobooks yet", systemImage: "book.closed",
                    description: Text("Add an audiobook source in Music Assistant, then it shows up here.")
                )
            }
        } else if shown.isEmpty {
            if search.isEmpty {
                ContentUnavailableView("Nothing in this filter", systemImage: "line.3.horizontal.decrease.circle")
            } else {
                ContentUnavailableView.search(text: search)
            }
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
        .frame(width: 170)
    }
}
