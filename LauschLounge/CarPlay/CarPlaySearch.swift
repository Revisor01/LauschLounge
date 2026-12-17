import CarPlay
import LauschLoungeKit

/// The keyboard search in the car: what the listener's own servers, shows and stations hold.
@MainActor
final class CarPlaySearch: NSObject, CPSearchTemplateDelegate {
    let template = CPSearchTemplate()
    private let first: CarPlayTab
    private let row: (MediaItem) -> CPListItem
    private let select: (MediaItem) async -> Void
    private var model: AppModel { AppModel.shared }
    private var results: [MediaItem] = []
    private var turn = 0

    /// Audio apps may show a search only from iOS 27 on; before that CarPlay ends the app.
    static var isAllowed: Bool {
        if #available(iOS 27, *) { true } else { false }
    }

    /// Hits of the kind `first` lead, because the search was opened from that tab.
    init(first: CarPlayTab, row: @escaping (MediaItem) -> CPListItem, select: @escaping (MediaItem) async -> Void) {
        self.first = first
        self.row = row
        self.select = select
        super.init()
        template.delegate = self
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String, completionHandler: @escaping ([CPListItem]) -> Void) {
        turn += 1
        let mine = turn
        Task {
            // Waits for a pause in typing, so not every letter becomes a request.
            try? await Task.sleep(for: .milliseconds(350))
            if mine == turn {
                let found = await find(searchText.trimmingCharacters(in: .whitespaces))
                if mine == turn { results = found }
            }
            completionHandler(results.map(listed))
        }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem, completionHandler: @escaping () -> Void) {
        Task {
            if let uri = item.userInfo as? String, let found = results.first(where: { $0.uri == uri }) { await select(found) }
            completionHandler()
        }
    }

    private func listed(_ item: MediaItem) -> CPListItem {
        let line = row(item)
        line.userInfo = item.uri
        let kind: String? = switch item.mediaType {
        case .album: String(localized: "Album")
        case .audiobook: String(localized: "Audiobook")
        case .podcast: String(localized: "Podcast")
        case .podcastEpisode: String(localized: "Episode")
        default: nil
        }
        let words = [kind, line.detailText].compactMap { $0 }.filter { !$0.isEmpty }
        line.setDetailText(words.joined(separator: " · "))
        return line
    }

    private func find(_ needle: String) async -> [MediaItem] {
        guard needle.count >= 2 else { return [] }
        let words = SearchQuery(needle)
        var lists: [CarPlayTab: [[MediaItem]]] = [:]
        if model.showsPodcasts {
            let shows = model.feeds.podcasts
            let episodes = shows.flatMap { model.feeds.episodes(of: $0) }.filter { words.rank($0.name) != nil }
            lists[.podcasts] = [shows.filter { words.coversAll([$0.name, $0.subtitle]) }, episodes.sorted { ($0.released ?? .distantPast) > ($1.released ?? .distantPast) }]
        }
        if model.showsRadio {
            lists[.radio] = [(model.radio.favorites + model.radio.recent).filter { words.coversAll([$0.name]) }]
        }
        async let music = model.showsMusic ? model.music.search(needle) : MusicLibrary.Found()
        async let books = model.showsAudiobooks ? await model.books.search(needle) : []
        let answers = await (music, books)
        lists[.music] = [answers.0.albums, answers.0.tracks, answers.0.playlists]
        lists[.audiobooks] = [[model.showsAudiobooks ? BookSearch.matches(needle, in: model.books.books, series: model.books.series) : [], answers.1].sequenced]
        let own = ShelfMix.alternating(lists[first] ?? [], limit: 6)
        let others = CarPlayTab.allCases.filter { $0 != first }.flatMap { lists[$0] ?? [] }
        return CarList.joined(own, ShelfMix.alternating(others, limit: 12), limit: 12)
    }
}
