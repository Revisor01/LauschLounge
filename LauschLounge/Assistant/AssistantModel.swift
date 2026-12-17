import Foundation
import LauschLoungeKit

/// The conversation with Claude, with the person's own key and model.
@MainActor
@Observable
final class AssistantModel {
    // Für 1.0 aus: Wünsche und Bibliothek gingen an einen fremden Dienst, die App verspricht aber nur eigene Server.
    static let offered = false

    struct Line: Identifiable, Equatable {
        enum Kind { case person, claude, failure }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    @ObservationIgnored private let keys = KeychainItem(service: "de.godsapp.lampion.claude")
    @ObservationIgnored private var assistant: ClaudeAssistant?
    @ObservationIgnored private weak var app: AppModel?
    private(set) var lines: [Line] = []
    private(set) var working = false
    /// Set while Claude's question about today's music waits for an answer.
    private(set) var awaitsDailyMusic = false
    private(set) var hasKey: Bool
    var model: ClaudeModel {
        didSet {
            UserDefaults.standard.set(model.rawValue, forKey: ClaudeModel.key)
            assistant = nil
        }
    }

    init() {
        hasKey = keys.value?.isEmpty == false
        model = ClaudeModel(stored: UserDefaults.standard.string(forKey: ClaudeModel.key))
    }

    func attach(_ app: AppModel) {
        self.app = app
    }

    /// Asked once per profile before the first request; the defaults are the active profile's own.
    var hasConsent: Bool { ClaudeConsent.isGiven(in: ActiveProfile.defaults) }

    func giveConsent() {
        ClaudeConsent.give(in: ActiveProfile.defaults)
    }

    func saveKey(_ key: String) {
        keys.save(key)
        hasKey = keys.value?.isEmpty == false
        assistant = nil
    }

    /// Hands a wish to Claude, which searches the library and plays on this device.
    func ask(_ text: String) async {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !working, hasConsent, let app else { return }
        lines.append(Line(kind: .person, text: said))
        let wish = awaitsDailyMusic ? DailyPlaylist.wish(music: said) : said
        awaitsDailyMusic = false
        guard let key = keys.value, !key.isEmpty else {
            lines.append(Line(kind: .failure, text: ClaudeError.missingKey.localizedDescription))
            return
        }
        let assistant = assistant ?? ClaudeAssistant(key: key, model: model, tools: LibraryTools(library: AssistantBridge(app: app)))
        self.assistant = assistant
        working = true
        defer { working = false }
        do {
            let answer = try await assistant.send(wish, situation: situation(app))
            lines.append(Line(kind: .claude, text: answer.isEmpty ? String(localized: "Done.") : answer))
        } catch {
            lines.append(Line(kind: .failure, text: error.localizedDescription))
        }
    }

    /// Asked in the app, not by Claude, so the question costs nothing.
    func askForDailyPlaylist() {
        guard !working else { return }
        lines.append(Line(kind: .claude, text: String(localized: "What music should play between your new episodes today? A mood, a genre or an artist – or just “like lately”.")))
        awaitsDailyMusic = true
    }

    func reset() {
        assistant = nil
        awaitsDailyMusic = false
        lines = []
    }

    /// The moment of the wish, so "something else" or "for the evening" make sense.
    private func situation(_ app: AppModel) -> String {
        var lines = ["Now: \(Date.now.formatted(.dateTime.weekday(.wide).hour().minute()))"]
        if let item = app.player.item {
            lines.append("Playing: \(item.name)\(item.subtitle.isEmpty ? "" : " – \(item.subtitle)") (\(app.isPlaying ? "playing" : "paused"))")
        }
        var sources: [String] = []
        if app.showsMusic { sources.append("music") }
        if app.showsAudiobooks { sources.append("audiobooks") }
        if app.showsPodcasts { sources.append("podcasts") }
        lines.append("Connected: \(sources.isEmpty ? "nothing" : sources.joined(separator: ", "))")
        return lines.joined(separator: "\n")
    }
}

/// The app's library as the assistant's tools see it.
@MainActor
final class AssistantBridge: AssistantLibrary {
    private weak var app: AppModel?

    init(app: AppModel) {
        self.app = app
    }

    func search(_ query: String, kind: LibraryTools.Kind) async -> [MediaItem] {
        guard let app else { return [] }
        var lists: [[MediaItem]] = []
        if kind == .any || kind == .music, app.showsMusic {
            let found = await app.music.search(query)
            lists += [found.tracks, found.albums, found.playlists]
        }
        if kind == .any || kind == .audiobook, app.showsAudiobooks {
            let held = BookSearch.matches(query, in: app.books.books, series: app.books.series)
            lists.append([held, await app.books.search(query)].sequenced)
        }
        if kind == .any || kind == .podcast, app.showsPodcasts {
            let words = SearchQuery(query)
            lists.append(app.feeds.podcasts.flatMap { show in
                app.feeds.episodes(of: show).filter { words.coversAll([$0.name, show.name]) }
            })
        }
        return ShelfMix.alternating(lists, limit: LibraryToolsLimit.search)
    }

    func newEpisodes() async -> [MediaItem] {
        guard let app, app.showsPodcasts else { return [] }
        return EpisodeFeed.current(latest: app.feeds.latestEpisodes, all: app.feeds.allEpisodes, states: app.episodeStates)
    }

    func musicOfTheDay() async -> [MediaItem] {
        guard let app, app.showsMusic else { return [] }
        let homes = app.music.homes.values
        return ShelfMix.alternating(homes.flatMap { [$0.recentlyPlayed, $0.tracks, $0.mostPlayed, $0.savedAlbums] }, limit: LibraryToolsLimit.search)
    }

    func listeningState(of item: MediaItem) async -> ListeningState {
        app?.listeningState(of: item) ?? .unplayed
    }

    func overview() async -> LibraryTools.Overview {
        guard let app, app.showsMusic else { return LibraryTools.Overview(genres: [], moods: []) }
        async let genres = app.plexMusic.tags(.genre)
        async let moods = app.plexMusic.tags(.mood)
        return await LibraryTools.Overview(genres: genres, moods: moods)
    }

    func tracks(moods: [String], genre: String?, limit: Int) async -> [MediaItem] {
        guard let app, app.showsMusic else { return [] }
        return await app.plexMusic.tracks(moods: moods, genre: genre, limit: limit)
    }

    func similar(to item: MediaItem) async -> [MediaItem] {
        guard let app, item.mediaType == .track else { return [] }
        return await app.similarTracks(to: item) ?? []
    }

    func journey(from start: MediaItem, to end: MediaItem) async -> [MediaItem] {
        guard let app, start.provider == "plex", end.provider == "plex" else { return [] }
        return await app.plexMusic.sonicPath(from: start, to: end)
    }

    func tracks(of item: MediaItem) async -> [MediaItem] {
        guard let app, [.album, .playlist, .artist].contains(item.mediaType) else { return [] }
        return (try? await app.music.tracks(of: item)) ?? []
    }

    func play(_ items: [MediaItem], mode: LibraryTools.Mode) async -> Int {
        guard let app else { return 0 }
        var row: [MediaItem] = []
        for item in items {
            switch item.mediaType {
            case .album, .playlist: row += (try? await app.music.tracks(of: item)) ?? []
            case .artist: continue
            default: row.append(item)
            }
        }
        guard !row.isEmpty else { return 0 }
        let option: QueueOption = switch mode {
        case .now: .play
        case .next: .next
        case .last: .add
        }
        app.play(row, option: option)
        return row.count
    }
}

private enum LibraryToolsLimit {
    static let search = 25
}
