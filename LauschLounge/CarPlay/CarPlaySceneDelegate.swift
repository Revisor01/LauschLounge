import CarPlay
import LauschLoungeKit

/// CarPlay: the phone's tabs as short lists, albums, playlists and podcasts to open, and the system's now-playing screen.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, @preconcurrency CPNowPlayingTemplateObserver {
    private var interface: CPInterfaceController?
    private var model: AppModel { AppModel.shared }
    private var lists: [CarPlayTab: CPListTemplate] = [:]
    /// What each tab shows, by URI, so a refresh that changes nothing leaves the rows and their covers alone.
    private var shown: [CarPlayTab: [[String]]] = [:]
    private var tabs: [CarPlayTab] = []
    /// Lists in CarPlay stay short, so the driver need not scroll far.
    private let limit = 12
    /// Templates CarPlay lets an audio app stack, the tabs included.
    private let depth = 5
    private var search: CarPlaySearch?
    /// The profile the tabs were built for; another one, switched in the car or on the phone, builds them anew.
    private var profileId: String?
    private var profiles: ProfileRegistry?
    private var playerRow: PlayerRow?

    /// What the buttons below the player depend on, so they are set anew only when it changes.
    private struct PlayerRow: Equatable {
        let chapters: Bool
        let speed: Double?
    }


    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        configureNowPlaying()
        showProfile()
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        interface = nil
        lists = [:]
        shown = [:]
        search = nil
        CPNowPlayingTemplate.shared.remove(self)
    }

    // MARK: Lists

    private func showProfile() {
        profileId = ProfileSession.shared.active.id
        search = nil
        buildRoot()
        // The car may start, or switch profiles, before the phone ever opened these screens.
        Task {
            async let music: Void = model.music.loadHome()
            async let books: Void = model.books.load()
            _ = await (music, books)
        }
    }

    private func buildRoot() {
        tabs = CarPlayTab.allCases.filter(\.isShown)
        profiles = ProfileSession.shared.registry
        shown = [:]
        lists = Dictionary(uniqueKeysWithValues: tabs.map { ($0, makeList($0)) })
        let root = CPTabBarTemplate(templates: tabs.compactMap { lists[$0] })
        interface?.setRootTemplate(root, animated: false, completion: nil)
        refresh()
    }

    private func makeList(_ tab: CarPlayTab) -> CPListTemplate {
        // Siri finds by voice what the keyboard, which many cars turn off while driving, cannot.
        let siri = CPAssistantCellConfiguration(position: .top, visibility: .always, assistantAction: .playMedia)
        let list = CPListTemplate(title: tab.title, sections: [], assistantCellConfiguration: siri)
        list.tabTitle = tab.title
        if let profiles, profiles.offersCarSwitch {
            list.leadingNavigationBarButtons = [CPBarButton(title: profiles.active.title) { [weak self] _ in self?.showProfiles() }]
        }
        list.tabImage = UIImage(systemName: tab.symbol)
        list.emptyViewTitleVariants = [String(localized: "Nothing here yet")]
        return list
    }

    /// Fills every list and watches the model, so lists follow when the phone loads or plays something.
    private func refresh() {
        guard interface != nil else { return }
        let contents = withObservationTracking {
            (ProfileSession.shared.registry, CarPlayTab.allCases.filter(\.isShown), tabs.map { ($0, content(for: $0)) })
        } onChange: { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        guard contents.0.activeId == profileId else { return showProfile() }
        guard contents.0 == profiles, contents.1 == tabs else { return buildRoot() }
        for (tab, groups) in contents.2 {
            let uris = groups.map { $0.items.map(\.uri) }
            guard shown[tab] != uris, let list = lists[tab] else { continue }
            shown[tab] = uris
            let sections = groups.map { group in
                CPListSection(items: group.items.map { row($0, details: group.details) }, header: group.title, sectionIndexTitle: nil)
            }
            list.updateSections(tab.isSearched && !sections.isEmpty && CarPlaySearch.isAllowed ? [CPListSection(items: [searchRow(tab)])] + sections : sections)
        }
    }

    private struct Group {
        let title: String
        let items: [MediaItem]
        /// A book opens its page instead of playing at once.
        var details = false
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
                Group(title: String(localized: "Recently Added"), items: recent, details: true),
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
        return groups.map { Group(title: $0.title, items: Array($0.items.prefix(limit)), details: $0.details) }.filter { !$0.items.isEmpty }
    }

    private func row(_ item: MediaItem, details: Bool = false) -> CPListItem {
        let detail = item.artists.first?.name ?? item.podcast?.name ?? item.authors.first
        let row = CPListItem(text: item.name, detailText: detail, image: UIImage(systemName: item.mediaType.symbolName))
        if opens(item) || (details && item.mediaType == .audiobook) { row.accessoryType = .disclosureIndicator }
        if item.mediaType == .audiobook || item.mediaType == .podcastEpisode, let duration = item.duration, duration > 0 {
            let state = model.playState(for: item)
            if state.fullyPlayed != true, let ms = state.resumePositionMs, ms > 0 { row.playbackProgress = min(1, Double(ms) / 1000 / duration) }
        }
        row.isPlaying = model.player.item?.uri == item.uri
        row.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.select(item, details: details)
                completion()
            }
        }
        Task { @MainActor [model] in
            guard let image = item.thumb, let url = model.imageURL(for: image, size: 200),
                  let loaded = await ArtworkLoader.shared.image(for: url, token: model.token(for: url)) else { return }
            row.setImage(loaded)
        }
        return row
    }

    /// Albums, playlists and podcasts open to their contents; everything else plays.
    private func opens(_ item: MediaItem) -> Bool {
        [.album, .playlist, .podcast].contains(item.mediaType)
    }

    private func select(_ item: MediaItem, details: Bool = false) async {
        switch item.mediaType {
        case .audiobook where details:
            await showBook(item)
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

    private func searchRow(_ tab: CarPlayTab) -> CPListItem {
        let line = CPListItem(text: String(localized: "Search"), detailText: nil, image: UIImage(systemName: "magnifyingglass"))
        line.handler = { [weak self] _, completion in
            self?.openSearch(from: tab)
            completion()
        }
        return line
    }

    private func openSearch(from tab: CarPlayTab) {
        let search = CarPlaySearch(first: tab) { [weak self] in
            self?.row($0, details: true) ?? CPListItem(text: $0.name, detailText: nil)
        } select: { [weak self] in
            await self?.select($0, details: true)
        }
        self.search = search
        interface?.pushTemplate(search.template, animated: true, completion: nil)
    }

    // MARK: Profiles

    private func showProfiles() {
        guard let interface, interface.templates.count < depth else { return }
        let rows = ProfileSession.shared.registry.carChoices.map { choice in
            let detail: String? = switch choice.state {
            case .current: String(localized: "Current Profile")
            case .locked: String(localized: "Protected")
            case .open: choice.profile.isChild ? String(localized: "Child's Profile") : nil
            }
            let line = CPListItem(text: choice.profile.title, detailText: detail, image: UIImage(systemName: choice.profile.symbol))
            line.isEnabled = choice.state != .locked
            line.handler = { [weak self] _, completion in
                let switched = choice.state == .open && ProfileSession.shared.activateInCar(choice.profile.id)
                // A switch builds the tabs anew; otherwise back to where the list was opened.
                if !switched { self?.interface?.popTemplate(animated: true, completion: nil) }
                completion()
            }
            return line
        }
        interface.pushTemplate(CPListTemplate(title: String(localized: "Profiles"), sections: [CPListSection(items: rows)]), animated: true, completion: nil)
    }

    // MARK: Books

    /// A book's page: who reads it, how much is left, and its chapters.
    private func showBook(_ item: MediaItem) async {
        let book = (try? await model.books.book(item))?.item ?? item
        let state = model.listeningState(of: book)
        var facts: [String] = []
        if !book.narrators.isEmpty { facts.append(String(localized: "Read by \(book.narrators.joined(separator: ", "))")) }
        let heard = model.isCurrent(book) ? model.position : Double(model.playState(for: book).resumePositionMs ?? 0) / 1000
        if state.isInProgress, let seconds = model.remainingSeconds(of: book) {
            let left = formatSpan(seconds)
            facts.append(String(localized: "\(left) left"))
        } else if let duration = book.duration, duration > 0 {
            facts.append(formatSpan(duration))
        }
        let start = row(book)
        start.setText(state.isInProgress ? String(localized: "Resume") : String(localized: "Play"))
        start.setDetailText(facts.joined(separator: " · "))
        let current = state.isInProgress ? model.chapters(of: book).index(at: heard) : nil
        var sections = [CPListSection(items: [start], header: book.authors.joined(separator: ", "), sectionIndexTitle: nil)]
        let chapters = chapterRows(of: book, current: current, limit: limit - 1)
        if !chapters.isEmpty { sections.append(CPListSection(items: chapters, header: String(localized: "Chapters"), sectionIndexTitle: nil)) }
        interface?.pushTemplate(CPListTemplate(title: book.name, sections: sections), animated: true, completion: nil)
    }

    private func chapterRows(of item: MediaItem, current: Int?, limit: Int) -> [CPListItem] {
        let chapters = model.chapters(of: item)
        return CarList.window(count: chapters.count, current: current, limit: limit).map { index in
            let chapter = chapters[index]
            let line = CPListItem(text: chapter.name, detailText: chapter.end.map { formatDuration($0 - chapter.start) })
            line.isPlaying = index == current && model.isCurrent(item)
            line.handler = { [weak self] _, completion in
                // Looked up again, because reading the audio may have moved the chapters since the list opened.
                if let self {
                    let latest = self.model.chapters(of: item)
                    self.model.playChapter(latest.count == chapters.count ? latest[index] : chapter, of: item)
                }
                self?.showNowPlaying()
                completion()
            }
            return line
        }
    }

    // MARK: Now playing

    private func showNowPlaying() {
        guard let interface, !(interface.topTemplate is CPNowPlayingTemplate) else { return }
        let player = CPNowPlayingTemplate.shared
        if interface.templates.contains(where: { $0 === player }) {
            interface.pop(to: player, animated: true, completion: nil)
        } else if interface.templates.count < depth {
            interface.pushTemplate(player, animated: true, completion: nil)
        }
    }

    /// The list button opens the chapters, or what comes next where there are none; the row below follows what plays.
    private func updatePlayerButtons() {
        guard interface != nil else { return }
        let (chapters, next, speed) = withObservationTracking {
            (!model.currentChapters.isEmpty, !model.player.upNext.isEmpty, model.player.isSpokenWord ? model.playbackSpeed : nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.updatePlayerButtons() }
        }
        let template = CPNowPlayingTemplate.shared
        template.upNextTitle = chapters ? String(localized: "Chapters") : String(localized: "Up Next")
        template.isUpNextButtonEnabled = chapters || next
        let row = PlayerRow(chapters: chapters, speed: speed)
        guard row != playerRow else { return }
        playerRow = row
        var buttons: [CPNowPlayingButton] = []
        if let speed { buttons = [speedButton(speed)] }
        if chapters { buttons = [chapterButton(forward: false)] + buttons + [chapterButton(forward: true)] }
        template.updateNowPlayingButtons(buttons)
    }

    private func chapterButton(forward: Bool) -> CPNowPlayingButton {
        let image = UIImage(systemName: forward ? "forward.end.fill" : "backward.end.fill") ?? UIImage()
        return CPNowPlayingImageButton(image: image) { [weak self] _ in
            guard let self, let target = self.model.currentChapters.jump(from: self.model.position, forward: forward) else { return }
            self.model.seek(to: target)
        }
    }

    /// Drawn here, because the system's own speed button showed 0× even while playing; each press moves to the next step.
    private func speedButton(_ speed: Double) -> CPNowPlayingButton {
        let text = speed.formatted(.number.precision(.fractionLength(0...2))) + "×"
        return CPNowPlayingImageButton(image: Self.image(of: text)) { [weak self] _ in
            guard let self else { return }
            let choices = AppModel.speedChoices
            let current = choices.firstIndex { abs($0 - self.model.playbackSpeed) < 0.01 } ?? choices.firstIndex(of: 1) ?? 0
            self.model.setPlaybackSpeed(choices[(current + 1) % choices.count])
        }
    }

    private static func image(of text: String) -> UIImage {
        let size = CPNowPlayingButtonMaximumImageSize
        var points = size.height * 0.6
        var drawn = NSAttributedString()
        // Verkleinert, bis auch „1,75×“ hineinpasst.
        repeat {
            drawn = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: points, weight: .semibold)])
            points -= 1
        } while drawn.size().width > size.width && points > 6
        let room = drawn.size()
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            drawn.draw(at: CGPoint(x: (size.width - room.width) / 2, y: (size.height - room.height) / 2))
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        guard let interface, interface.templates.count < depth, let item = model.player.item else { return }
        let chapters = model.currentChapters
        let rows = chapters.isEmpty ? queueRows() : chapterRows(of: item, current: chapters.index(at: model.position), limit: limit)
        guard !rows.isEmpty else { return }
        let title = chapters.isEmpty ? String(localized: "Up Next") : String(localized: "Chapters")
        interface.pushTemplate(CPListTemplate(title: title, sections: [CPListSection(items: rows)]), animated: true, completion: nil)
    }

    private func queueRows() -> [CPListItem] {
        model.player.upNext.prefix(limit).map { entry in
            let line = row(entry.item)
            line.accessoryType = .none
            line.handler = { [weak self] _, completion in
                // Looked up again, because the queue may have moved on since the list opened.
                if let self, let position = self.model.player.queue.firstIndex(where: { $0.id == entry.id }) { self.model.player.jump(to: position) }
                self?.showNowPlaying()
                completion()
            }
            return line
        }
    }

    private func configureNowPlaying() {
        let template = CPNowPlayingTemplate.shared
        template.add(self)
        template.isAlbumArtistButtonEnabled = false
        playerRow = nil
        updatePlayerButtons()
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

    /// Stations are few enough to pick from the list.
    var isSearched: Bool { self != .radio }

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
