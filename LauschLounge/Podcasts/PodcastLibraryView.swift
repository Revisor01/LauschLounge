import SwiftUI
import LauschLoungeKit

/// The podcast tab: the newest episode of each show, all episodes, and the shows, straight from their feeds.
struct PodcastLibraryView: View {
    enum Section: String {
        case new, episodes, shows
    }

    @Environment(AppModel.self) private var model
    @AppStorage("podcasts.section", store: ActiveProfile.defaults) private var sectionRaw = Section.new.rawValue
    @AppStorage("podcasts.feedUnplayedOnly", store: ActiveProfile.defaults) private var unplayedOnly = false
    @State private var search = ""
    @State private var adding = false
    @State private var exportFile: URL?

    private var section: Section { Section(rawValue: sectionRaw) ?? .new }
    private var feeds: LocalPodcastStore { model.feeds }

    private var podcasts: [MediaItem] { feeds.podcasts }
    private var latestEpisodes: [MediaItem] { feeds.latestEpisodes }
    private var allEpisodes: [MediaItem] { feeds.allEpisodes }
    private var loading: Bool { feeds.refreshing }
    private var loadProgress: SyncProgress? { feeds.progress }

    private func podcast(of episode: MediaItem) -> MediaItem { feeds.podcast(of: episode) }

    private func matches(_ item: MediaItem, podcast: MediaItem? = nil) -> Bool {
        let query = SearchQuery(search)
        guard !query.words.isEmpty else { return true }
        return query.coversAll([item.name, item.publisher ?? "", podcast?.name ?? ""])
    }

    var body: some View {
        List {
            Picker("Show", selection: $sectionRaw) {
                Text("New").tag(Section.new.rawValue)
                Text("Episodes").tag(Section.episodes.rawValue)
                Text("Podcasts").tag(Section.shows.rawValue)
            }
            .pickerStyle(.segmented)
            // The same gap under the title as the other tabs.
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowSeparator(.hidden)
            switch section {
            case .new: newest
            case .episodes: episodes
            case .shows: shows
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
            await feeds.refresh()
        }
        .refreshable { await feeds.refresh(force: true) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            NavigationLink {
                DownloadedEpisodesView()
            } label: {
                Label("Downloaded", systemImage: "arrow.down.circle")
            }
        }
        if !model.isLocked {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Podcasts", systemImage: "plus") {
                    Button("Add Podcast", systemImage: "magnifyingglass") { adding = true }
                    if !feeds.isEmpty, let exportFile {
                        ShareLink(item: exportFile) {
                            Label("Export as OPML", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .task(id: feeds.subscriptions.count) { exportFile = writeExport() }
            }
        }
    }

    /// The share sheet needs a file with a name, not bare data.
    private func writeExport() -> URL? {
        guard !feeds.isEmpty else { return nil }
        let file = URL.temporaryDirectory.appending(path: String(localized: "Listen Lounge") + " Podcasts.opml")
        return (try? feeds.opml().write(to: file, options: .atomic)) == nil ? nil : file
    }

    // MARK: New

    /// Episodes begun and not finished, the last heard first, as cards like the audiobooks'.
    @ViewBuilder
    private var continueShelf: some View {
        let heard = Dictionary(model.history.entries.map { ($0.item.uri, $0.lastPlayed) }, uniquingKeysWith: max)
        let started = ListeningShelf.started(allEpisodes, states: model.episodeStates, lastHeard: heard)
            .filter { matches($0, podcast: podcast(of: $0)) }
        if !started.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeading(title: "Continue Listening")
                    .padding(.horizontal)
                OutsideTheList(content: ScrollView(.horizontal, showsIndicators: false) {
                    // At most twenty cards; a lazy stack reports no height before it has drawn them.
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(started) { ContinueCard(item: $0, podcast: podcast(of: $0), opensThroughTab: true) }
                    }
                    .padding(.horizontal)
                }
                .environment(model))
            }
            // Edge to edge, so the cards scroll out under the screen's border like the audiobooks' shelves.
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 12, trailing: 0))
            .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private var newest: some View {
        continueShelf
        // Finished episodes leave the list; the Episodes section still has them.
        let newEpisodes = PodcastPlaylist.newEpisodes.episodes(feeds, states: model.episodeStates)
            .filter { matches($0, podcast: podcast(of: $0)) }
        let unplayed = PodcastPlaylist.allUnplayed.episodes(feeds, states: model.episodeStates)
            .filter { matches($0, podcast: podcast(of: $0)) }
        // Begun episodes stay here until heard, also once a newer one of their show came out.
        let latest = EpisodeFeed.current(latest: latestEpisodes, all: allEpisodes, states: model.episodeStates)
            .filter { matches($0, podcast: podcast(of: $0)) }
        if !unplayed.isEmpty {
            SectionHeading(title: "Playlists")
                .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
            if !newEpisodes.isEmpty {
                PlaylistHeader(playlist: .newEpisodes, episodes: newEpisodes)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            PlaylistHeader(playlist: .allUnplayed, episodes: unplayed)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
                .listRowSeparator(.hidden)
        }
        if !latest.isEmpty {
            SectionHeading(title: "Latest")
                .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
            loadingRow
            // Plain rows rather than list sections, whose headers stick to the top and stack over the headings.
            ForEach(ReleaseGroup.split(latest), id: \.group) { group in
                Text(group.group.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 2, trailing: 16))
                    .listRowSeparator(.hidden)
                ForEach(group.episodes) { episode in
                    EpisodeRow(episode: episode, podcast: podcast(of: episode), showsPodcast: true)
                }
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

    // MARK: Shows

    @ViewBuilder
    private var shows: some View {
        // Pinned shows first, otherwise in the store's order.
        let pinned = podcasts.filter { model.settings(of: $0).pinned == true }
        let others = podcasts.filter { model.settings(of: $0).pinned != true }
        ForEach((pinned + others).filter { matches($0) }) { podcast in
            NavigationLink {
                PodcastDetailView(podcast: podcast)
            } label: {
                HStack(spacing: 12) {
                    ItemArtwork(item: podcast, size: 200, cornerRadius: 8, showsSource: false)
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
            } else {
                ContentUnavailableView {
                    Label("No podcasts yet", systemImage: "mic")
                } description: {
                    if model.isLocked {
                        Text("Parents choose the podcasts for this profile in the settings.")
                    } else {
                        Text("Find a podcast by name, paste its feed address, or import the list from another podcast app.")
                    }
                } actions: {
                    if !model.isLocked {
                        Button("Add Podcast") { adding = true }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.fill)
                    }
                }
            }
        } else if !search.isEmpty, section == .shows, podcasts.allSatisfy({ !matches($0) }) {
            ContentUnavailableView.search(text: search)
        }
    }
}

/// A section title on a tab's start page, alike on every tab.
struct SectionHeading: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The two playlists of the podcast tab, worked out afresh from the feeds wherever they show.
enum PodcastPlaylist: Hashable {
    case newEpisodes, allUnplayed

    var title: LocalizedStringKey {
        switch self {
        case .newEpisodes: "New Episodes"
        case .allUnplayed: "All Unplayed"
        }
    }

    var symbol: String {
        switch self {
        case .newEpisodes: "sparkles"
        case .allUnplayed: "tray.full"
        }
    }

    @MainActor
    func episodes(_ feeds: LocalPodcastStore, states: [String: PlayState]) -> [MediaItem] {
        switch self {
        case .newEpisodes: EpisodeFeed.playlist(feeds.latestEpisodes, states: states)
        case .allUnplayed: EpisodeFeed.playlist(feeds.allEpisodes, states: states)
        }
    }
}

/// A playlist of unheard episodes with a drawn cover, its length and a play button; the rest of the row opens its episodes.
private struct PlaylistHeader: View {
    @Environment(AppModel.self) private var model
    let playlist: PodcastPlaylist
    let episodes: [MediaItem]

    var body: some View {
        let total = episodes.compactMap(\.duration).reduce(0, +)
        HStack(alignment: .center, spacing: 16) {
            PlaylistCover(title: playlist.title, symbol: playlist.symbol)
                .frame(width: Appearance.shared.cover(120), height: Appearance.shared.cover(120))
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title)
                    .font(.title2.weight(.bold))
                Text("\(episodes.count) unplayed · \(formatSpan(total))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    model.play(episodes)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Play")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.fill)
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        // A hidden link behind the row, so the play button keeps its own tap.
        .background {
            NavigationLink {
                PodcastPlaylistView(playlist: playlist)
            } label: {
                EmptyView()
            }
            .opacity(0)
        }
    }
}

/// The episodes of a playlist in the order they would play.
struct PodcastPlaylistView: View {
    @Environment(AppModel.self) private var model
    let playlist: PodcastPlaylist
    @State private var confirmsAllPlayed = false

    var body: some View {
        let episodes = playlist.episodes(model.feeds, states: model.episodeStates)
        let total = episodes.compactMap(\.duration).reduce(0, +)
        List {
            HStack(alignment: .center, spacing: 16) {
                PlaylistCover(title: playlist.title, symbol: playlist.symbol)
                    .frame(width: Appearance.shared.cover(100), height: Appearance.shared.cover(100))
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(episodes.count) unplayed · \(formatSpan(total))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        model.play(episodes)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                            Text("Play")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.fill)
                    .disabled(episodes.isEmpty)
                }
                Spacer(minLength: 0)
            }
            .listRowSeparator(.hidden)
            ForEach(episodes) { episode in
                EpisodeRow(episode: episode, podcast: model.feeds.podcast(of: episode), showsPodcast: true)
            }
        }
        .listStyle(.plain)
        .overlay {
            if episodes.isEmpty {
                ContentUnavailableView("All heard", systemImage: "checkmark.circle", description: Text("New episodes show up here as soon as they come out."))
            }
        }
        .navigationTitle(playlist.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Mark All as Played", systemImage: "checkmark.circle") { confirmsAllPlayed = true }
                    .disabled(episodes.isEmpty)
                    // Am Knopf, damit die Rückfrage dort aufgeht und nicht mitten in der Liste.
                    .confirmationDialog("Mark all episodes as played?", isPresented: $confirmsAllPlayed, titleVisibility: .visible) {
                        Button("Mark All as Played") { model.markAllPlayed(episodes) }
                    }
            }
        }
    }
}

/// A cover drawn for a playlist that has none: the accent as a gradient, a symbol and the name.
struct PlaylistCover: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(LinearGradient(colors: [Theme.fill, Theme.fill.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(alignment: .topLeading) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .padding(10)
            }
            .overlay(alignment: .bottomLeading) {
                Text(title)
                    .font(.headline.weight(.heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(10)
            }
            .foregroundStyle(.white)
            .shadow(color: Theme.accent.opacity(0.3), radius: 10, y: 4)
            .accessibilityHidden(true)
    }
}

extension ReleaseGroup {
    var title: LocalizedStringKey {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .thisWeek: "This Week"
        case .thisMonth: "This Month"
        case .older: "Earlier"
        case .undated: "Without a Date"
        }
    }
}
