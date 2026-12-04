import SwiftUI
import LampionKit

/// One podcast: cover, description and its episodes, newest first.
struct PodcastDetailView: View {
    @Environment(AppModel.self) private var model
    let podcast: MediaItem
    @AppStorage("podcasts.unplayedOnly") private var unplayedOnly = false
    @State private var full: MediaItem?
    @State private var episodes: [MediaItem] = []
    @State private var loaded = false
    @State private var failed: String?
    @Environment(\.dismiss) private var dismiss

    private var show: MediaItem { full ?? podcast }

    var body: some View {
        let source = podcast.isFromFeed ? model.feeds.episodes(of: podcast) : episodes
        let shown = ListeningShelf.episodes(source, unplayedOnly: unplayedOnly, states: model.episodeStates)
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
                    ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
                } else if !loaded, !podcast.isFromFeed {
                    ProgressView()
                }
            }
        }
        .navigationTitle(show.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.client != nil) { await load() }
        .refreshable { await load() }
        .toolbar {
            if podcast.isFromFeed {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Unfollow", systemImage: "minus.circle", role: .destructive) {
                            model.feeds.unsubscribe(podcast)
                            dismiss()
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 16) {
                ItemArtwork(item: show, size: 400, cornerRadius: 10)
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
        if podcast.isFromFeed {
            full = model.feeds.subscription(of: podcast)?.mediaItem
            return await model.feeds.refresh()
        }
        guard let client = model.client else { return }
        async let details = try? client.item(uri: podcast.uri)
        do {
            let fresh = try await client.podcastEpisodes(podcast)
            model.forgetPlayStates(for: fresh)
            episodes = fresh
            loaded = true
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
        if let details = await details { full = details }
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
        HStack(spacing: 12) {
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
                    .overlay(alignment: .bottomTrailing) {
                        ProgressRing(state: state, size: 18)
                            .padding(2)
                            .background(.background, in: Circle())
                            .offset(x: 5, y: 5)
                    }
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
            Button {
                if model.isCurrent(episode) { model.transport(.playPause) } else { model.play(episode) }
            } label: {
                Image(systemName: model.isCurrent(episode) && model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(model.isCurrent(episode) && model.isPlaying ? Text("Pause") : Text("Play \(episode.name)"))
        }
        .swipeActions(edge: .trailing) {
            PlayedToggle(item: episode).tint(Theme.accent)
        }
        .swipeActions(edge: .leading) {
            DownloadActions(item: episode, podcast: podcast).tint(.blue)
            Button("Play Next", systemImage: "text.insert") { model.play(episode, option: .next) }
            Button("Add to Queue", systemImage: "text.append") { model.play(episode, option: .add) }
                .tint(.gray)
        }
        .contextMenu {
            Button("Play", systemImage: "play") { model.play(episode) }
            Button("Play Next", systemImage: "text.insert") { model.play(episode, option: .next) }
            Button("Add to Queue", systemImage: "text.append") { model.play(episode, option: .add) }
            PlayedToggle(item: episode)
            DownloadActions(item: episode, podcast: podcast)
        }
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
