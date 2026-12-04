import SwiftUI
import LampionKit

/// The podcast tab: the newest episode of each show, all episodes, and the shows.
struct PodcastLibraryView: View {
    enum Section: String {
        case new, episodes, shows, downloads
    }

    @Environment(AppModel.self) private var model
    @AppStorage("podcasts.section") private var sectionRaw = Section.new.rawValue
    @AppStorage("podcasts.feedUnplayedOnly") private var unplayedOnly = false
    @State private var search = ""

    private var section: Section { Section(rawValue: sectionRaw) ?? .new }
    private var spoken: SpokenWordStore { model.spoken }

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
        .task(id: model.client != nil) { await spoken.loadPodcasts(client: model.client) }
        .refreshable { await spoken.loadPodcasts(client: model.client, force: true) }
    }

    // MARK: New

    @ViewBuilder
    private var newest: some View {
        // Finished episodes leave the list; the Episodes section still has them.
        let latest = EpisodeFeed.playlist(spoken.latestEpisodes, states: model.playStates)
            .filter { matches($0, podcast: spoken.podcast(of: $0)) }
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
                EpisodeRow(episode: episode, podcast: spoken.podcast(of: episode), showsPodcast: true)
            }
        } else {
            loadingRow
        }
    }

    // MARK: Episodes

    @ViewBuilder
    private var episodes: some View {
        let all = ListeningShelf.episodes(spoken.allEpisodes, unplayedOnly: unplayedOnly, states: model.playStates)
            .filter { matches($0, podcast: spoken.podcast(of: $0)) }
        Picker("Show", selection: $unplayedOnly) {
            Text("Unplayed").tag(true)
            Text("All").tag(false)
        }
        .pickerStyle(.segmented)
        .listRowSeparator(.hidden)
        loadingRow
        ForEach(all) { episode in
            EpisodeRow(episode: episode, podcast: spoken.podcast(of: episode), showsPodcast: true)
        }
    }

    // MARK: Downloads

    @ViewBuilder
    private var downloaded: some View {
        let records = model.downloads.index.records.filter { matches($0.item, podcast: $0.podcast) }
        ForEach(records) { record in
            EpisodeRow(episode: record.item, podcast: record.podcast ?? spoken.podcast(of: record.item), showsPodcast: true)
        }
    }

    // MARK: Shows

    @ViewBuilder
    private var shows: some View {
        ForEach(spoken.podcasts.filter { matches($0) }) { podcast in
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
        if spoken.feedLoading {
            HStack(spacing: 8) {
                ProgressView()
                Text("Checking for new episodes…")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if spoken.podcasts.isEmpty {
            if let failed = spoken.podcastsError {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            } else if !spoken.podcastsLoaded {
                ProgressView()
            } else {
                ContentUnavailableView(
                    "No podcasts yet", systemImage: "mic",
                    description: Text("Add a podcast source in Music Assistant, then it shows up here.")
                )
            }
        } else if section == .downloads, model.downloads.index.records.isEmpty {
            ContentUnavailableView(
                "No downloads", systemImage: "arrow.down.circle",
                description: Text("Swipe right on an episode or open it to download. Downloads play without the server, also on the go.")
            )
        } else if !search.isEmpty, section == .shows, spoken.podcasts.allSatisfy({ !matches($0) }) {
            ContentUnavailableView.search(text: search)
        }
    }
}
