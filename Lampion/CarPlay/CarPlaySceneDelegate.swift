import CarPlay
import LampionKit

/// CarPlay: the phone's tabs as short lists, albums, playlists and podcasts to open, and the system's now-playing screen.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interface: CPInterfaceController?
    private var model: AppModel { AppModel.shared }
    private var lists: [CarPlayTab: CPListTemplate] = [:]
    /// What each tab shows, by URI, so a refresh that changes nothing leaves the rows and their covers alone.
    private var shown: [CarPlayTab: [[String]]] = [:]
    private var tabs: [CarPlayTab] = []
    /// Lists in CarPlay stay short, so the driver need not scroll far.
    private let limit = 12

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        configureNowPlaying()
        buildRoot()
        // The car may start before the phone ever opened these screens.
        Task {
            async let music: Void = model.music.loadHome()
            async let books: Void = model.books.load()
            _ = await (music, books)
        }
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        interface = nil
        lists = [:]
        shown = [:]
    }

    // MARK: Lists

    private func buildRoot() {
        tabs = CarPlayTab.allCases.filter(\.isShown)
        shown = [:]
        lists = Dictionary(uniqueKeysWithValues: tabs.map { ($0, makeList($0)) })
        let root = CPTabBarTemplate(templates: tabs.compactMap { lists[$0] })
        interface?.setRootTemplate(root, animated: false, completion: nil)
        refresh()
    }

    private func makeList(_ tab: CarPlayTab) -> CPListTemplate {
        let list = CPListTemplate(title: tab.title, sections: [])
        list.tabTitle = tab.title
        list.tabImage = UIImage(systemName: tab.symbol)
        list.emptyViewTitleVariants = [String(localized: "Nothing here yet")]
        return list
    }

    /// Fills every list and watches the model, so lists follow when the phone loads or plays something.
    private func refresh() {
        guard interface != nil else { return }
        let contents = withObservationTracking {
            (CarPlayTab.allCases.filter(\.isShown), tabs.map { ($0, content(for: $0)) })
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        guard contents.0 == tabs else { return buildRoot() }
        for (tab, groups) in contents.1 {
            let uris = groups.map { $0.items.map(\.uri) }
            guard shown[tab] != uris, let list = lists[tab] else { continue }
            shown[tab] = uris
            list.updateSections(groups.map { CPListSection(items: $0.items.map(row), header: $0.title, sectionIndexTitle: nil) })
        }
    }

    private struct Group {
        let title: String
        let items: [MediaItem]
    }

    private func content(for tab: CarPlayTab) -> [Group] {
        let groups: [Group]
        switch tab {
        case .music:
            let home = model.music.home
            groups = [
                Group(title: String(localized: "Recently Played"), items: home?.recentlyPlayed ?? []),
                Group(title: String(localized: "Recently Added"), items: home?.recentAlbums ?? []),
                Group(title: String(localized: "Playlists"), items: home?.playlists ?? []),
                Group(title: String(localized: "Most Played"), items: home?.mostPlayed ?? []),
            ]
        case .audiobooks:
            let books = model.books
            let recent = books.books.sorted { ($0.details.added ?? .distantPast) > ($1.details.added ?? .distantPast) }
            groups = [
                Group(title: String(localized: "Continue Listening"), items: books.continueListening),
                Group(title: String(localized: "Continue Series"), items: SeriesShelf.continuing(books.series, states: model.bookStates, hidden: books.hiddenSeries, lastHeard: model.bookLastHeard, keepWeeks: books.seriesKeepWeeks)),
                Group(title: String(localized: "Recently Added"), items: recent),
            ]
        case .podcasts:
            groups = [
                Group(title: String(localized: "Latest"), items: model.feeds.latestEpisodes),
                Group(title: String(localized: "Podcasts"), items: model.feeds.podcasts),
            ]
        case .radio:
            groups = [
                Group(title: String(localized: "Favorites"), items: model.radio.favorites),
                Group(title: String(localized: "Recently Played"), items: model.radio.recent),
            ]
        }
        return groups.map { Group(title: $0.title, items: Array($0.items.prefix(limit))) }.filter { !$0.items.isEmpty }
    }

    private func row(_ item: MediaItem) -> CPListItem {
        let detail = item.artists.first?.name ?? item.podcast?.name ?? item.authors.first
        let row = CPListItem(text: item.name, detailText: detail, image: UIImage(systemName: item.mediaType.symbolName))
        if opens(item) { row.accessoryType = .disclosureIndicator }
        if item.mediaType == .audiobook || item.mediaType == .podcastEpisode, let duration = item.duration, duration > 0 {
            let state = model.playState(for: item)
            if state.fullyPlayed != true, let ms = state.resumePositionMs, ms > 0 { row.playbackProgress = min(1, Double(ms) / 1000 / duration) }
        }
        row.isPlaying = model.player.item?.uri == item.uri
        row.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.select(item)
                completion()
            }
        }
        Task { @MainActor [model] in
            guard let image = item.images.first, let url = model.imageURL(for: image, size: 200),
                  let loaded = await ArtworkLoader.shared.image(for: url, token: model.token(for: url)) else { return }
            row.setImage(loaded)
        }
        return row
    }

    /// Albums, playlists and podcasts open to their contents; everything else plays.
    private func opens(_ item: MediaItem) -> Bool {
        [.album, .playlist, .podcast].contains(item.mediaType)
    }

    private func select(_ item: MediaItem) async {
        switch item.mediaType {
        case .album, .playlist:
            guard let tracks = try? await model.music.tracks(of: item), !tracks.isEmpty else { return }
            push(item.name, [Group(title: "", items: tracks)]) { [weak self] track in
                self?.model.play(collection: item, tracks: tracks, startingAt: track)
                self?.showNowPlaying()
            }
        case .podcast:
            let episodes = model.feeds.episodes(of: item)
            guard !episodes.isEmpty else { return }
            push(item.name, [Group(title: "", items: Array(episodes.prefix(50)))]) { [weak self] episode in
                self?.model.play(episode)
                self?.showNowPlaying()
            }
        default:
            model.play(item)
            showNowPlaying()
        }
    }

    /// A list one level down; its rows play in place.
    private func push(_ title: String, _ groups: [Group], play: @escaping (MediaItem) -> Void) {
        let sections = groups.map { group in
            CPListSection(items: group.items.map { item in
                let row = row(item)
                row.accessoryType = .none
                row.handler = { _, completion in
                    play(item)
                    completion()
                }
                return row
            })
        }
        interface?.pushTemplate(CPListTemplate(title: title, sections: sections), animated: true, completion: nil)
    }

    // MARK: Now playing

    private func showNowPlaying() {
        guard let interface, !(interface.topTemplate is CPNowPlayingTemplate) else { return }
        interface.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    /// Spoken word wants its speed at hand in the car too; each press moves to the next step.
    private func configureNowPlaying() {
        let template = CPNowPlayingTemplate.shared
        template.isUpNextButtonEnabled = false
        template.isAlbumArtistButtonEnabled = false
        let rate = CPNowPlayingPlaybackRateButton { [weak self] _ in
            guard let self else { return }
            let choices = AppModel.speedChoices
            let current = choices.firstIndex { abs($0 - self.model.playbackSpeed) < 0.01 } ?? choices.firstIndex(of: 1) ?? 0
            self.model.setPlaybackSpeed(choices[(current + 1) % choices.count])
        }
        template.updateNowPlayingButtons([rate])
    }
}

/// The tabs, shown as the phone shows them.
enum CarPlayTab: CaseIterable, Hashable {
    case music, audiobooks, podcasts, radio

    @MainActor var isShown: Bool {
        let model = AppModel.shared
        switch self {
        case .music: return model.showsMusic
        case .audiobooks: return model.showsAudiobooks
        case .podcasts: return model.showsPodcasts
        case .radio: return model.showsRadio
        }
    }

    var title: String {
        switch self {
        case .music: String(localized: "Music")
        case .audiobooks: String(localized: "Audiobooks")
        case .podcasts: String(localized: "Podcasts")
        case .radio: String(localized: "Radio")
        }
    }

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .audiobooks: "books.vertical"
        case .podcasts: "dot.radiowaves.left.and.right"
        case .radio: "antenna.radiowaves.left.and.right"
        }
    }
}
