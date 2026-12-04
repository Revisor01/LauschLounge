import SwiftUI
import LampionKit

/// The podcast tab: the newest episode of each show, all episodes, and the shows.
/// Once this iPhone follows podcasts itself, they replace the server's.
struct PodcastLibraryView: View {
    enum Section: String {
        case new, episodes, shows, downloads
    }

    @Environment(AppModel.self) private var model
    @AppStorage("podcasts.section") private var sectionRaw = Section.new.rawValue
    @AppStorage("podcasts.feedUnplayedOnly") private var unplayedOnly = false
    @State private var search = ""
    @State private var adding = false
    @State private var adopting = false
    @State private var exportFile: URL?

    private var section: Section { Section(rawValue: sectionRaw) ?? .new }
    private var spoken: SpokenWordStore { model.spoken }
    private var feeds: LocalPodcastStore { model.feeds }
    private var onPhone: Bool { !feeds.isEmpty }

    private var podcasts: [MediaItem] { onPhone ? feeds.podcasts : spoken.podcasts }
    private var latestEpisodes: [MediaItem] { onPhone ? feeds.latestEpisodes : spoken.latestEpisodes }
    private var allEpisodes: [MediaItem] { onPhone ? feeds.allEpisodes : spoken.allEpisodes }
    private var loading: Bool { onPhone ? feeds.refreshing : spoken.feedLoading }
    private var loadProgress: SyncProgress? { onPhone ? feeds.progress : spoken.feedProgress }

    private func podcast(of episode: MediaItem) -> MediaItem {
        episode.isFromFeed ? feeds.podcast(of: episode) : spoken.podcast(of: episode)
    }

    /// Shows from the server that this iPhone could follow itself.
    private var adoptable: [MediaItem] { spoken.podcasts.filter { $0.subscribedFeed != nil } }

    private func matches(_ item: MediaItem, podcast: MediaItem? = nil) -> Bool {
        let needle = search.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return true }
        return [item.name, item.publisher ?? "", podcast?.name ?? ""].contains { $0.localizedStandardContains(needle) }
    }

    var body: some View {
        List {
            Picker("Show", selection: $sectionRaw) {
                Text("New").tag(Section.new.rawValue)
                Text("Episodes").tag(Section.episodes.rawValue)
                Text("Podcasts").tag(Section.shows.rawValue)
                Text("Downloads").tag(Section.downloads.rawValue)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
            adoptRow
            switch section {
            case .new: newest
            case .episodes: episodes
            case .shows: shows
            case .downloads: downloaded
            }
        }
        .listStyle(.plain)
        .overlay { emptyState }
        .navigationTitle("Podcasts")
        .searchable(text: $search, prompt: Text("Filter"))
        .toolbar { toolbar }
        .sheet(isPresented: $adding) { AddPodcastView() }
        .task {
            await feeds.load()
            if onPhone { await feeds.refresh() }
        }
        .task(id: model.client != nil) {
            await feeds.load()
            if !onPhone { await spoken.loadPodcasts(client: model.client) }
        }
        .refreshable {
            if onPhone { await feeds.refresh(force: true) } else { await spoken.loadPodcasts(client: model.client, force: true) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Podcasts", systemImage: "plus") {
                Button("Add Podcast", systemImage: "magnifyingglass") { adding = true }
                if adoptable.contains(where: { $0.subscribedFeed.map { !feeds.isSubscribed($0) } ?? false }) {
                    Button("Take Over from Music Assistant", systemImage: "arrow.down.to.line") { adopt() }
                }
                if onPhone, let exportFile {
                    ShareLink(item: exportFile) {
                        Label("Export as OPML", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .task(id: feeds.subscriptions.count) { exportFile = writeExport() }
        }
    }

    /// Moves the server's shows and what was heard of them to this iPhone in one step.
    private func adopt() {
        adopting = true
        Task {
            await feeds.adopt(podcasts: spoken.podcasts, episodes: spoken.allEpisodes)
            adopting = false
            sectionRaw = Section.new.rawValue
        }
    }

    /// The share sheet needs a file with a name, not bare data.
    private func writeExport() -> URL? {
        guard onPhone else { return nil }
        let file = URL.temporaryDirectory.appending(path: "Lampion Podcasts.opml")
        return (try? feeds.opml().write(to: file, options: .atomic)) == nil ? nil : file
    }

    /// Offers the move while the server still provides the podcasts.
    @ViewBuilder
    private var adoptRow: some View {
        if !onPhone, !adoptable.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Podcasts on this iPhone", systemImage: "iphone")
                    .font(.headline)
                Text("Lampion can follow your \(adoptable.count) podcasts itself, straight from their feeds, and keeps what you have heard. They then play on the iPhone and over AirPlay, without the server.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    adopt()
                } label: {
                    if adopting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Take Over Podcasts").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(adopting)
            }
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: New

    @ViewBuilder
    private var newest: some View {
        // Finished episodes leave the list; the Episodes section still has them.
        let latest = EpisodeFeed.playlist(latestEpisodes, states: model.episodeStates)
            .filter { matches($0, podcast: podcast(of: $0)) }
        let playlist = latest
        if !latest.isEmpty {
            Button {
                model.play(playlist)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.accent, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Play Newest Episodes")
                            .font(.headline)
                        Text("\(playlist.count) unplayed, newest first")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(playlist.isEmpty)
            .listRowSeparator(.hidden)
            loadingRow
            ForEach(latest) { episode in
                EpisodeRow(episode: episode, podcast: podcast(of: episode), showsPodcast: true)
            }
        } else {
            loadingRow
        }
    }

    // MARK: Episodes

    @ViewBuilder
    private var episodes: some View {
        let all = ListeningShelf.episodes(allEpisodes, unplayedOnly: unplayedOnly, states: model.episodeStates)
            .filter { matches($0, podcast: podcast(of: $0)) }
        Picker("Show", selection: $unplayedOnly) {
            Text("Unplayed").tag(true)
            Text("All").tag(false)
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)
        loadingRow
        ForEach(all) { episode in
            EpisodeRow(episode: episode, podcast: podcast(of: episode), showsPodcast: true)
        }
    }

    // MARK: Downloads

    @ViewBuilder
    private var downloaded: some View {
        let records = model.downloads.index.records.filter { $0.item.mediaType == .podcastEpisode && matches($0.item, podcast: $0.podcast) }
        ForEach(records) { record in
            EpisodeRow(episode: record.item, podcast: record.podcast ?? podcast(of: record.item), showsPodcast: true)
        }
    }

    // MARK: Shows

    @ViewBuilder
    private var shows: some View {
        ForEach(podcasts.filter { matches($0) }) { podcast in
            NavigationLink {
                PodcastDetailView(podcast: podcast)
            } label: {
                HStack(spacing: 12) {
                    ItemArtwork(item: podcast, size: 200, cornerRadius: 8)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(podcast.name)
                            .lineLimit(2)
                        if let publisher = podcast.publisher {
                            Text(publisher)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    /// Shown while episodes still arrive, so a short list does not look final.
    @ViewBuilder
    private var loadingRow: some View {
        if loading {
            SyncProgressRow(title: "Checking for new episodes…", progress: loadProgress)
                .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if podcasts.isEmpty {
            if !feeds.loaded {
                ProgressView()
            } else if model.client == nil {
                ContentUnavailableView {
                    Label("No podcasts yet", systemImage: "mic")
                } description: {
                    Text("Find a podcast by name, paste its feed address, or import the list from another podcast app.")
                } actions: {
                    Button("Add Podcast") { adding = true }
                        .buttonStyle(.borderedProminent)
                }
            } else if let failed = spoken.podcastsError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !spoken.podcastsLoaded {
                ProgressView()
            } else {
                ContentUnavailableView {
                    Label("No podcasts yet", systemImage: "mic")
                } description: {
                    Text("Find a podcast by name, paste its feed address, or import the list from another podcast app.")
                } actions: {
                    Button("Add Podcast") { adding = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        } else if section == .downloads, !model.downloads.index.records.contains(where: { $0.item.mediaType == .podcastEpisode }) {
            ContentUnavailableView(
                "No downloads", systemImage: "arrow.down.circle",
                description: Text("Swipe right on an episode or open it to download. Downloads play without the server, also on the go.")
            )
        } else if !search.isEmpty, section == .shows, podcasts.allSatisfy({ !matches($0) }) {
            ContentUnavailableView.search(text: search)
        }
    }
}
