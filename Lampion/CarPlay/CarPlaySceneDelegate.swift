import CarPlay
import LampionKit

/// CarPlay: four lists of what is most likely wanted in the car, and the system's now-playing screen.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPTabBarTemplateDelegate {
    private var interface: CPInterfaceController?
    private var model: AppModel { AppModel.shared }
    /// Lists in CarPlay stay short, so the driver need not scroll far.
    private let limit = 12

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        let lists = CarPlayTab.allCases.filter(\.isShown).map(template)
        let tabs = CPTabBarTemplate(templates: lists)
        tabs.delegate = self
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        interface = nil
    }

    func tabBarTemplate(_ tabBarTemplate: CPTabBarTemplate, didSelect selectedTemplate: CPTemplate) {
        guard let list = selectedTemplate as? CPListTemplate, let tab = list.userInfo as? CarPlayTab else { return }
        list.updateSections(sections(for: tab))
    }

    private func template(for tab: CarPlayTab) -> CPListTemplate {
        let list = CPListTemplate(title: tab.title, sections: sections(for: tab))
        list.tabTitle = tab.title
        list.tabImage = UIImage(systemName: tab.symbol)
        list.userInfo = tab
        list.emptyViewTitleVariants = [String(localized: "Nothing here yet")]
        return list
    }

    private func sections(for tab: CarPlayTab) -> [CPListSection] {
        switch tab {
        case .music:
            let home = model.music.home
            return [
                section(String(localized: "Recently Played"), home?.recentlyPlayed ?? []),
                section(String(localized: "Playlists"), home?.playlists ?? []),
            ].compactMap { $0 }
        case .audiobooks:
            return [section(String(localized: "Continue Listening"), model.books.continueListening)].compactMap { $0 }
        case .podcasts:
            return [section(String(localized: "Latest"), model.feeds.latestEpisodes)].compactMap { $0 }
        case .radio:
            return [
                section(String(localized: "Favorites"), model.radio.favorites),
                section(String(localized: "Recently Played"), model.radio.recent),
            ].compactMap { $0 }
        }
    }

    private func section(_ title: String, _ items: [MediaItem]) -> CPListSection? {
        guard !items.isEmpty else { return nil }
        return CPListSection(items: items.prefix(limit).map(row), header: title, sectionIndexTitle: nil)
    }

    private func row(_ item: MediaItem) -> CPListItem {
        let detail = item.artists.first?.name ?? item.podcast?.name ?? item.authors.first
        let row = CPListItem(text: item.name, detailText: detail, image: UIImage(systemName: item.mediaType.symbolName))
        row.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.play(item)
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

    /// Albums and playlists play from their first track; everything else plays as it is.
    private func play(_ item: MediaItem) async {
        if item.mediaType == .album || item.mediaType == .playlist {
            guard let tracks = try? await model.music.tracks(of: item), !tracks.isEmpty else { return }
            model.play(collection: item, tracks: tracks)
        } else {
            model.play(item)
        }
        interface?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }
}

/// The tabs, shown as the phone shows them.
enum CarPlayTab: CaseIterable {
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
