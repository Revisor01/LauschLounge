import SwiftUI
import LauschLoungeKit

/// One podcast: cover, description and its episodes, newest first.
struct PodcastDetailView: View {
    @Environment(AppModel.self) private var model
    let podcast: MediaItem
    @AppStorage("podcasts.unplayedOnly", store: ActiveProfile.defaults) private var unplayedOnly = false
    @State private var full: MediaItem?
    @State private var episodes: [MediaItem] = []
    @State private var loaded = false
    @State private var failed: String?
    @State private var showsSettings = false
    @State private var confirmsAllPlayed = false
    @Environment(\.dismiss) private var dismiss

    private var show: MediaItem { full ?? podcast }

    var body: some View {
        let source = podcast.isFromFeed ? model.feeds.episodes(of: podcast) : episodes
        let filtered = ListeningShelf.episodes(source, unplayedOnly: unplayedOnly, states: model.episodeStates)
        let shown = model.settings(of: podcast).oldestFirst == true ? Array(filtered.reversed()) : filtered
        List {
            Section {
                header
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                ForEach(shown) { episode in
                    EpisodeRow(episode: episode, podcast: show)
                }
            } header: {
                HStack {
                    Text("\(shown.count) Episodes")
                    Spacer()
                    Picker("Show", selection: $unplayedOnly) {
                        Text("Unplayed").tag(true)
                        Text("All").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                .textCase(nil)
            }
        }
        .listStyle(.plain)
        .overlay {
            if source.isEmpty {
                if let failed = podcast.isFromFeed ? model.feeds.failures[podcast.itemId] : failed {
                    ContentUnavailableView {
                        Label("Could not load", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(failed)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                } else if !loaded, !podcast.isFromFeed {
                    ProgressView()
                }
            }
        }
        .navigationTitle(show.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showsSettings) { PodcastSettingsView(podcast: podcast) }
        .toolbar {
            if podcast.isFromFeed {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis.circle") {
                        if !model.isLocked, let website = show.details.links.first(where: { $0.type == "website" }).flatMap({ LinkPolicy.webPage($0.url) }) {
                            Link(destination: website) { Label("Open Website", systemImage: "safari") }
                        }
                        Button("Mark All as Played", systemImage: "checkmark.circle") { confirmsAllPlayed = true }
                            .disabled(source.allSatisfy { model.listeningState(of: $0).isFinished })
                        let records = model.downloads.index.records.filter { ($0.podcast ?? model.feeds.podcast(of: $0.item)).uri == podcast.uri }
                        Button("Remove Downloads", systemImage: "trash") {
                            for record in records { model.downloads.remove(record.item) }
                        }
                        .disabled(records.isEmpty)
                        Button("Podcast Settings", systemImage: "slider.horizontal.3") { showsSettings = true }
                        if !model.isLocked {
                            Button("Unfollow", systemImage: "minus.circle", role: .destructive) {
                                model.feeds.unsubscribe(podcast)
                                dismiss()
                            }
                        }
                    }
                    // On the menu, so the question opens from the button that asked it, not the middle of the list.
                    .confirmationDialog("Mark all episodes as played?", isPresented: $confirmsAllPlayed, titleVisibility: .visible) {
                        Button("Mark All as Played") { model.markAllPlayed(source) }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                ItemArtwork(item: show, size: 400, cornerRadius: 10, showsSource: false)
                    .frame(width: 120, height: 120)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                VStack(alignment: .leading, spacing: 4) {
                    Text(show.name)
                        .font(.title3.weight(.semibold))
                        .lineLimit(4)
                    if let publisher = show.publisher {
                        Text(publisher)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if !show.details.genres.isEmpty {
                        Text(show.details.genres.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
            }
            if let description = show.details.description {
                ExpandableNotes(text: ShowNotes.attributed(description), collapsedLines: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load() async {
        full = model.feeds.subscription(of: podcast)?.mediaItem
        await model.feeds.refresh()
        loaded = true
    }
}

/// An episode in a list: state ring, title, date and length, with a play button.
struct EpisodeRow: View {
    @Environment(AppModel.self) private var model
    let episode: MediaItem
    let podcast: MediaItem
    /// Lists that mix shows name the show above each episode.
    var showsPodcast = false

    var body: some View {
        let state = model.listeningState(of: episode)
        NavigationLink {
            EpisodeDetailView(episode: episode, podcast: podcast)
        } label: {
            HStack(spacing: 12) {
                ArtworkView(
                    url: (episode.thumb ?? podcast.thumb).flatMap { model.imageURL(for: $0, size: 160) },
                    fallbackURL: podcast.thumb.flatMap { model.imageURL(for: $0, size: 160) },
                    mediaType: .podcastEpisode, cornerRadius: 6
                )
                .frame(width: 52, height: 52)
                .overlay { CoverStatus(item: episode, cornerRadius: 6, showsSource: false) }
                VStack(alignment: .leading, spacing: 3) {
                    if showsPodcast, !podcast.name.isEmpty {
                        Text(podcast.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .lineLimit(1)
                    }
                    Text(episode.name)
                        .font(.body.weight(state == .unplayed ? .semibold : .regular))
                        .foregroundStyle(state.isFinished ? .secondary : .primary)
                        .lineLimit(2)
                    EpisodeFacts(episode: episode)
                }
            }
        }
        .swipeActions(edge: .trailing) {
            PlayedToggle(item: episode).tint(Theme.accent).labelStyle(.iconOnly)
        }
        .swipeActions(edge: .leading) {
            Group {
                DownloadActions(item: episode, podcast: podcast).tint(.blue)
                Button("Play Next", systemImage: "text.insert") { model.play(episode, option: .next) }
                Button("Add to Queue", systemImage: "text.append") { model.play(episode, option: .add) }
                    .tint(.gray)
            }
            .labelStyle(.iconOnly)
        }
        .contextMenu { EpisodeMenu(episode: episode, podcast: podcast) }
    }
}

/// The long press on an episode, alike in lists and on the continue-listening cards.
struct EpisodeMenu: View {
    @Environment(AppModel.self) private var model
    let episode: MediaItem
    let podcast: MediaItem

    var body: some View {
        Button("Play", systemImage: "play") { model.play(episode) }
        Button("Play Next", systemImage: "text.insert") { model.play(episode, option: .next) }
        Button("Add to Queue", systemImage: "text.append") { model.play(episode, option: .add) }
        PlayedToggle(item: episode)
        DownloadActions(item: episode, podcast: podcast)
        // The share sheet leads to messages and other apps, which a child's profile keeps closed.
        if !model.isLocked, let link = EpisodeShare.page(of: episode) ?? EpisodeShare.audio(of: episode) {
            ShareLink(item: link, subject: Text(verbatim: episode.name)) {
                Label("Share Link", systemImage: "link")
            }
        }
        if !model.isLocked, let seconds = heardUpTo, seconds > 0, let link = EpisodeShare.audio(of: episode, at: seconds) {
            ShareLink(item: link, subject: Text(verbatim: episode.name), message: Text("From \(formatDuration(seconds)) on")) {
                Label("Share Link at Current Time", systemImage: "link.badge.plus")
            }
        }
    }

    /// The point playing now, or where listening stopped.
    private var heardUpTo: Double? {
        if model.isCurrent(episode) { return model.position }
        guard model.listeningState(of: episode).isInProgress, let duration = episode.duration, let left = model.remainingSeconds(of: episode) else { return nil }
        return duration - left
    }
}

/// Date and length of an episode, or the time left once started.
struct EpisodeFacts: View {
    @Environment(AppModel.self) private var model
    let episode: MediaItem

    var body: some View {
        HStack(spacing: 6) {
            DownloadBadge(item: episode)
            if let released = episode.released {
                Text(released, format: .dateTime.day().month(.abbreviated).year())
            }
            if model.listeningState(of: episode).isInProgress, let left = model.remainingSeconds(of: episode) {
                Text(verbatim: "·")
                Text("\(formatSpan(left)) left")
            } else if let duration = episode.duration, duration > 0 {
                Text(verbatim: "·")
                Text(formatSpan(duration))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
