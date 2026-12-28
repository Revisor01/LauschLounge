import BackgroundTasks
import UserNotifications
import SwiftUI
import WidgetKit
import LauschLoungeKit

/// App state: the connected sources, the player on this iPhone and what it plays.
@MainActor
@Observable
final class AppModel {
    var errorMessage: String?
    var showsNowPlaying = false
    /// The rating or tip request that is due now; the tab view shows it and reports back.
    var pendingAsk: FeedbackAsks.Ask?
    @ObservationIgnored private var feedback: FeedbackAsks = {
        UserDefaults.standard.data(forKey: "feedbackAsks").flatMap { try? JSONDecoder().decode(FeedbackAsks.self, from: $0) } ?? FeedbackAsks()
    }()

    /// A page the player asked to open in its tab; the tab view takes it and clears it.
    var openingPage: MediaItem?

    /// One model for the phone and the car, so both play from the same queue; a new one comes with each profile.
    static var shared: AppModel { ProfileSession.shared.model }

    /// Who listens; a child's profile is locked until the device owner opens it.
    let profile: ListenerProfile
    // Festgehalten, weil Aufgaben dieses Modells nach einem Profilwechsel weiterlaufen und sonst ins neue Profil schrieben.
    @ObservationIgnored private let defaults = ActiveProfile.defaults
    @ObservationIgnored private var isShutDown = false
    /// In a child's profile: whether the owner opened it for settings, until the app goes to the background.
    var parentUnlocked = false
    var isLocked: Bool { profile.isChild && !parentUnlocked }

    // MARK: Sources

    let plex = PlexLink()
    let plexMusic: PlexMusicStore
    let subsonic = SubsonicLink()
    let jellyfin = JellyfinLink()
    let listeningServices = ListeningServicesStore()
    let cloud: CloudSync
    let audiobookshelf = AudiobookshelfLink()
    let books: BookStore
    let feeds = LocalPodcastStore()
    let assistant = AssistantModel()
    let episodeChapters = ChapterStore()
    let radio = RadioStore()
    let music: MusicLibrary
    let downloads = DownloadManager()
    let player = PhonePlayer()

    /// Podcasts and radio need no account, so the person decides whether their tabs show.
    var showsPodcasts: Bool {
        didSet { defaults.set(showsPodcasts, forKey: "tabs.podcasts") }
    }
    var showsRadio: Bool {
        didSet { defaults.set(showsRadio, forKey: "tabs.radio") }
    }
    /// How many of the newest episodes of each podcast are kept on the iPhone; 0 is off.
    var autoDownloadCount: Int {
        didSet {
            defaults.set(autoDownloadCount, forKey: "podcasts.autoDownload")
            downloadNewEpisodes()
            scheduleRefresh()
        }
    }
    var autoDownloadWiFiOnly: Bool {
        didSet { defaults.set(autoDownloadWiFiOnly, forKey: "podcasts.autoDownload.wifi") }
    }
    /// When downloaded episodes go once heard; a podcast may have its own.
    var episodeRemoval: RemovalPolicy {
        didSet {
            defaults.set(try? JSONEncoder().encode(episodeRemoval), forKey: "downloads.removal.episodes")
            removeHeardDownloads()
        }
    }
    /// Per podcast, keyed by its uri; only podcasts set apart from the general settings are in here.
    private(set) var podcastSettings: [String: PodcastSettings]
    /// When a download was first seen heard, for episodes marked heard without being played to the end here.
    @ObservationIgnored private var heardSeen: [String: Date]
    var removesFinishedBooks: Bool {
        didSet {
            defaults.set(removesFinishedBooks, forKey: "downloads.removeHeard.books")
            removeHeardDownloads()
        }
    }

    /// What was heard, newest first: on this iPhone and, for audiobooks, on other players of the server.
    private(set) var history: ListeningHistory
    /// Only what this iPhone heard; that is what is saved.
    private var ownHistory: ListeningHistory
    /// Listenings from the server before these dates stay out, once removed from the history here.
    @ObservationIgnored private var forgotten: [String: Date]
    @ObservationIgnored private var forgottenAll: Date?
    @ObservationIgnored private var lastHeardURI: String?
    @ObservationIgnored private let historyFile = ActiveProfile.support.appending(path: "history.json")
    /// How long this iPhone played, by day and kind.
    private(set) var listeningLog: ListeningLog
    @ObservationIgnored private var listeningSince: (date: Date, kind: ListeningLog.Kind, item: MediaItem?)?
    @ObservationIgnored private var listeningClock: Task<Void, Never>?
    @ObservationIgnored private let logFile = ActiveProfile.support.appending(path: "listening-log.json")
    /// Set once the welcome has been seen; sources can be added later in Settings.
    var isSetUp: Bool {
        didSet { defaults.set(isSetUp, forKey: "setup.done") }
    }

    var showsMusic: Bool { plex.isSignedIn || subsonic.isConnected || jellyfin.isConnected }
    var showsAudiobooks: Bool { audiobookshelf.isConnected || books.servers.contains(where: \.isOn) }

    init(profile: ListenerProfile) {
        self.profile = profile
        // Other profiles stay on this device; the Apple account and so iCloud belong to the owner.
        cloud = CloudSync(allowed: profile.isMain)
        let defaults = ActiveProfile.defaults
        showsPodcasts = defaults.object(forKey: "tabs.podcasts") as? Bool ?? true
        showsRadio = defaults.object(forKey: "tabs.radio") as? Bool ?? true
        autoDownloadCount = defaults.integer(forKey: "podcasts.autoDownload")
        autoDownloadWiFiOnly = defaults.object(forKey: "podcasts.autoDownload.wifi") as? Bool ?? true
        episodeRemoval = defaults.data(forKey: "downloads.removal.episodes").flatMap { try? JSONDecoder().decode(RemovalPolicy.self, from: $0) }
            ?? (defaults.bool(forKey: "downloads.removeHeard.episodes") ? .whenHeard : .never)
        podcastSettings = defaults.data(forKey: "podcasts.settings").flatMap { try? JSONDecoder().decode([String: PodcastSettings].self, from: $0) } ?? [:]
        heardSeen = defaults.dictionary(forKey: "downloads.heardSeen") as? [String: Date] ?? [:]
        removesFinishedBooks = defaults.bool(forKey: "downloads.removeHeard.books")
        let own = (try? Data(contentsOf: historyFile)).flatMap { try? JSONDecoder().decode(ListeningHistory.self, from: $0) } ?? ListeningHistory()
        ownHistory = own
        history = own
        listeningLog = (try? Data(contentsOf: logFile)).flatMap { try? JSONDecoder().decode(ListeningLog.self, from: $0) } ?? ListeningLog()
        forgotten = defaults.dictionary(forKey: "history.forgotten") as? [String: Date] ?? [:]
        forgottenAll = defaults.object(forKey: "history.forgottenAll") as? Date
        isSetUp = defaults.bool(forKey: "setup.done")
        plexMusic = PlexMusicStore(link: plex)
        music = MusicLibrary(plexLink: plex, plex: plexMusic, subsonic: subsonic, jellyfin: jellyfin)
        books = BookStore(link: audiobookshelf, jellyfin: jellyfin, plex: plex, plexMusic: plexMusic)
        player.resolve = { [weak self] item in
            guard let self else { throw MediaError.unavailable }
            return try await self.source(of: item)
        }
        player.resumeOf = { [weak self] item in self?.resumePoint(of: item) ?? 0 }
        player.knownResumeOf = { [weak self] item in self?.knownResume(of: item) }
        assistant.attach(self)
        player.speedOf = { [weak self] item in
            item.mediaType == .audiobook ? self?.bookSpeeds.speed(of: item.uri) : self?.ownSettings(of: item)?.speed
        }
        player.outroOf = { [weak self] item in self?.ownSettings(of: item)?.skipOutro }
        player.finishOf = { [weak self] item in
            self?.ownSettings(of: item)?.finishAt ?? FinishSetting.percent(for: item.mediaType)
        }
        player.volumeOf = { entry in
            guard entry.item.mediaType == .track, MusicSetting.evensLoudness else { return 1 }
            let details = entry.item.details
            return Loudness.volume(gain: details.gain, albumGain: details.albumGain, album: entry.collection?.mediaType == .album)
        }
        player.onProgress = { [weak self] item, seconds, finished in self?.heard(item, seconds: seconds, finished: finished) }
        player.onChange = { [weak self] in self?.playerChanged() }
        player.onTick = { [weak self] in self?.updateLockScreen() }
        player.rewindTarget = { [weak self] position, pause, interrupted in
            let back = interrupted ? Double(PlaybackOption.interruptionRewind) : (PlaybackOption.autoRewind ? AutoRewind.seconds(afterPause: pause) : 0)
            guard back > 0 else { return nil }
            return AutoRewind.target(position: position, back: back, chapters: self?.currentChapters ?? [])
        }
        lockScreen.handler = { [weak self] command in self?.remote(command) }
        PlaybackIntentRunner.handler = { [weak self] command in self?.intent(command) }
        books.onSessions = { [weak self] in self?.updateHistory() }
        updateHistory()
        downloads.onSettled = { [weak self] uri, outcome in self?.downloadSettled(uri, outcome) }
        resumeQueuedDownloads()
        feeds.onEpisodes = { [weak self] in
            self?.removeHeardDownloads()
            self?.downloadNewEpisodes()
            self?.announceNewEpisodes()
        }
        feeds.cloud = cloud
        radio.cloud = cloud
        cloud.local = { [weak self] in self?.localCloudState() ?? CloudState() }
        cloud.apply = { [weak self] state in self?.applyCloud(state) }
        Task { [weak self, feeds, cloud] in
            await feeds.load()
            self?.player.alignRestored()
            self?.dropHeardFromPlayer()
            cloud.start()
        }
        if let snapshot = queueStore.load(QueueSnapshot.self, key: Self.queueKey) { player.restore(snapshot) }
        if let saved = bookmarkStore.load(Bookmarks.self, key: "all") { bookmarks = saved }
    }

    /// The row left in this profile, waiting in the mini player on return.
    @ObservationIgnored private let queueStore = DiskCache(directory: ActiveProfile.support.appending(path: "Player", directoryHint: .isDirectory))
    private static let queueKey = "queue"
    @ObservationIgnored private var wasPlaying = false
    @ObservationIgnored private var wasActive = false

    private func saveQueue() {
        queueStore.save(player.snapshot, key: Self.queueKey)
    }

    // MARK: iCloud

    /// What this device holds; entries without a time of their own count as oldest, so iCloud wins over them.
    private func localCloudState() -> CloudState {
        var state = CloudState()
        for subscription in feeds.subscriptions {
            state.feeds[subscription.feed.absoluteString] = Stamped(subscription.title, updated: subscription.added)
        }
        state.episodes = feeds.states.stamped
        for (index, station) in radio.favorites.enumerated() {
            state.stations[station.uri] = Stamped(station, updated: Date(timeIntervalSince1970: Double(index)))
        }
        for (uri, marks) in bookmarks.items where Self.sharesBookmarksInCloud(uri) {
            for mark in marks { state.bookmarks[CloudState.bookmarkKey(uri, time: mark.time)] = Stamped(mark, updated: mark.created) }
        }
        return state
    }

    private func applyCloud(_ state: CloudState) {
        let changes = state.feedChanges(subscribed: Set(feeds.subscriptions.map(\.feed)))
        for feed in changes.drop { feeds.unsubscribe(feed: feed) }
        if !changes.follow.isEmpty {
            let entries = changes.follow.map { OPML.Entry(title: $0.value, feed: $0.key) }
            Task { await feeds.subscribe(entries, reportsToCloud: false) }
        }
        feeds.applyStates(state.episodes)
        dropHeardFromPlayer()
        let removed = Set(state.stations.filter { $0.value.isRemoved }.map(\.key))
        radio.applyFavorites(state.favoriteStations, removed: removed)
        let before = bookmarks
        for (key, entry) in state.bookmarks where entry.isRemoved {
            if let parts = CloudState.bookmarkParts(key) { bookmarks.remove(at: parts.time, from: parts.uri) }
        }
        for (uri, marks) in state.bookmarkLists {
            for mark in marks { bookmarks.add(mark, to: uri) }
        }
        if bookmarks != before { saveBookmarks() }
    }

    // MARK: Lyrics

    static let lrclibKey = "music.lrclib"

    /// A song's words: Plex's own first, then LRCLIB where allowed; nil when neither has them.
    func lyrics(of item: MediaItem) async -> Transcript? {
        if let key = item.plexRatingKey, let client = try? await plex.musicClient(), let words = try? await client.lyrics(ratingKey: key) {
            return words
        }
        guard defaults.object(forKey: Self.lrclibKey) as? Bool ?? true,
              let artist = item.artists.first?.name ?? item.album?.name else { return nil }
        return await LRCLib.lyrics(artist: artist, title: item.name, album: item.album?.name, duration: item.duration)
    }

    // MARK: Bookmarks

    @ObservationIgnored private let bookmarkStore = DiskCache(directory: ActiveProfile.support.appending(path: "Bookmarks", directoryHint: .isDirectory))
    private(set) var bookmarks = Bookmarks()
    /// What went wrong the last time a bookmark was to reach the server.
    var bookmarkError: String?

    /// Episodes share their bookmarks through iCloud; books from Audiobookshelf keep them there.
    private static func sharesBookmarksInCloud(_ uri: String) -> Bool { uri.hasPrefix("feed://episode/") }

    private func saveBookmarks() { bookmarkStore.save(bookmarks, key: "all") }

    /// Takes the server's bookmarks of a book from Audiobookshelf as they stand.
    func refreshBookmarks(of item: MediaItem) async {
        guard let id = item.audiobookshelfId, let client = audiobookshelf.client, let marks = try? await client.bookmarks(of: id) else { return }
        bookmarks.replace(item.uri, with: marks)
        saveBookmarks()
    }

    /// Marks the point playing now; the note says the chapter until the listener writes one.
    @discardableResult
    func addBookmark() async -> Bookmark? {
        guard let item = player.item, item.mediaType != .radio else { return nil }
        let seconds = position
        let mark = Bookmark(time: Int(seconds), note: Bookmarks.suggestedNote(at: seconds, chapters: currentChapters))
        let isNew = !bookmarks.of(item.uri).contains { $0.time == mark.time }
        return await save(mark, in: item, isNew: isNew) ? mark : nil
    }

    /// Stores a bookmark here and where it is shared; false when the server refused it.
    @discardableResult
    func save(_ mark: Bookmark, in item: MediaItem, isNew: Bool) async -> Bool {
        if let id = item.audiobookshelfId, let client = audiobookshelf.client {
            do {
                try await client.save(mark, in: id, isNew: isNew)
            } catch {
                bookmarkError = error.localizedDescription
                return false
            }
        }
        bookmarks.add(mark, to: item.uri)
        saveBookmarks()
        if Self.sharesBookmarksInCloud(item.uri) { cloud.bookmark(mark, at: mark.time, of: item.uri) }
        return true
    }

    func removeBookmark(_ mark: Bookmark, from item: MediaItem) async {
        if let id = item.audiobookshelfId, let client = audiobookshelf.client {
            do {
                try await client.removeBookmark(at: mark.time, in: id)
            } catch {
                bookmarkError = error.localizedDescription
                return
            }
        }
        bookmarks.remove(at: mark.time, from: item.uri)
        saveBookmarks()
        if Self.sharesBookmarksInCloud(item.uri) { cloud.bookmark(nil, at: mark.time, of: item.uri) }
    }

    // MARK: Covers

    /// Where a cover loads from, by the source it belongs to.
    func imageURL(for image: MediaImage, size: Int = 0) -> URL? {
        switch image.provider {
        case "plex": plexMusic.imageURL(path: image.path, size: size)
        case Subsonic.provider: subsonic.client?.imageURL(coverArt: image.path, size: max(size, 200))
        case Jellyfin.provider: jellyfin.client?.imageURL(itemId: image.path, size: max(size, 200))
        case "abs": audiobookshelf.imageURL(path: image.path)
        default: URL(string: image.path)
        }
    }

    /// The key a cover needs, only for the source's own server; covers from elsewhere load without one.
    func token(for url: URL) -> String? {
        audiobookshelf.owns(url) ? audiobookshelf.key : nil
    }

    // MARK: Now playing

    var nowPlaying: NowPlaying? {
        guard let entry = player.entry else { return nil }
        let item = entry.item
        // A chapter's own picture stands in for the cover while the chapter plays.
        let chapterPicture = currentChapter()?.image.flatMap(URL.init(string:))
        return NowPlaying(
            title: item.name, subtitle: subtitle(of: entry),
            artwork: chapterPicture ?? (item.thumb ?? entry.collection?.thumb).flatMap { imageURL(for: $0, size: 600) },
            duration: player.duration, mediaType: item.mediaType, source: item.provider
        )
    }

    var isPlaying: Bool { player.isPlaying }

    /// The artist of a track, the show of an episode, the author of a book, the country of a station.
    func subtitle(of entry: PhonePlayer.Entry) -> String {
        switch entry.item.mediaType {
        case .podcastEpisode: entry.item.podcast?.name ?? entry.collection?.name ?? ""
        case .radio: entry.item.publisher ?? ""
        default: entry.item.subtitle
        }
    }

    /// Whether the album or playlist is what plays now.
    func isCurrent(collection: MediaItem) -> Bool {
        return player.entry?.collection?.uri == collection.uri
    }

    func isPlaying(collection: MediaItem) -> Bool { isPlaying && isCurrent(collection: collection) }

    /// Loads an album's or playlist's tracks and plays them from the top.
    func playWhole(_ collection: MediaItem) async {
        do {
            let tracks = try await music.tracks(of: collection)
            guard !tracks.isEmpty else { return }
            play(collection: collection, tracks: tracks)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func isCurrent(_ item: MediaItem) -> Bool {
        return player.entry?.item.uri == item.uri
    }

    var position: Double { player.position }

    /// How far the audio on this iPhone is loaded.
    var loadedPosition: Double? { player.loaded }

    func livePosition(at date: Date) -> Double { player.position }

    /// Bars for the waveform scrubber; no source measures loudness, so they are drawn from the track's name.
    func waveformSamples(for item: MediaItem, count: Int) async -> [Float] {
        WaveformSamples.decorative(seed: item.uri, count: count)
    }

    // MARK: Playing

    /// Plays one item with the rest of its show behind it, or puts it next or last in the row.
    func play(_ item: MediaItem, collection: MediaItem? = nil, option: QueueOption = .play) {
        let followers = option == .play ? playOn(after: item) : []
        play([item] + followers, startingAt: item, collection: collection, option: option)
    }

    /// The episodes after this one as its show lists them, or the volumes after a book in its series; heard ones left out.
    private func playOn(after item: MediaItem) -> [MediaItem] {
        guard defaults.object(forKey: PlayOn.key) as? Bool ?? true else { return [] }
        if item.mediaType == .audiobook {
            return PlayOn.following(item, in: books.series) { listeningState(of: $0).isFinished }
        }
        guard item.mediaType == .podcastEpisode, item.provider == LocalFeed.provider else { return [] }
        let podcast = feeds.podcast(of: item)
        let episodes = feeds.episodes(of: podcast)
        let list = settings(of: podcast).oldestFirst == true ? episodes.reversed() : episodes
        return PlayOn.following(item, in: list) { listeningState(of: $0).isFinished }
    }

    /// Plays the books of a series still to hear, one after another.
    func playSeries(_ series: AudiobookSeries) {
        play(SeriesShelf.playRow(series, states: bookStates))
    }

    /// Plays items in a row, from `start` on.
    func play(_ items: [MediaItem], startingAt start: MediaItem? = nil, collection: MediaItem? = nil, option: QueueOption = .play, shuffle: Bool = false) {
        guard !items.isEmpty else { return }
        let entries = items.map { PhonePlayer.Entry($0, collection: collection) }
        switch option {
        case .next, .replaceNext: player.enqueue(entries, next: true)
        case .add: player.enqueue(entries, next: false)
        default:
            let index = start.flatMap { wanted in items.firstIndex { $0.uri == wanted.uri } } ?? 0
            player.play(entries, startingAt: index, shuffle: shuffle)
        }
    }

    /// Starts an album or playlist track by track.
    func play(collection: MediaItem, tracks: [MediaItem], startingAt start: MediaItem? = nil, shuffle: Bool = false) {
        play(tracks, startingAt: start, collection: collection, shuffle: shuffle)
    }

    var isShuffled: Bool { player.shuffled }

    var repeatState: RepeatMode {
        return switch player.repeatMode {
        case .off: .off
        case .all: .all
        case .one: .one
        }
    }

    func toggleShuffle() {
        player.toggleShuffle()
    }

    func cycleRepeat() {
        player.cycleRepeat()
    }

    func transport(_ command: TransportCommand) {
        if command == .play || (command == .playPause && !isPlaying) { restartSleepTimerIfDue() }
        switch command {
        case .play: player.resume()
        case .pause: player.pause()
        case .playPause: player.toggle()
        case .stop: player.stop()
        case .next: player.next()
        case .previous: player.previous()
        }
    }

    func seek(to seconds: Double) {
        player.seek(to: seconds)
    }

    func skip(seconds: Int) {
        let factor = PlaybackOption.skipAcceleration ? skipAcceleration.factor(at: .now) : 1
        player.skip(seconds * factor)
    }

    @ObservationIgnored private var skipAcceleration = SkipAcceleration()

    var playbackSpeed: Double { player.speed }

    func mediaFacts() async -> MediaFacts? { await player.facts() }

    func setPlaybackSpeed(_ speed: Double) {
        if let item = player.item, bookSpeeds.speed(of: item.uri) != nil { setOwnSpeed(speed, for: item) }
        player.setSpeed(speed)
    }

    /// Speeds of single books, per profile.
    private(set) var bookSpeeds: OwnSpeeds = ActiveProfile.defaults.data(forKey: "book.speeds")
        .flatMap { try? JSONDecoder().decode(OwnSpeeds.self, from: $0) } ?? OwnSpeeds()

    /// Gives a book its own speed, or back to the general one with nil.
    func setOwnSpeed(_ speed: Double?, for item: MediaItem) {
        bookSpeeds.set(speed, for: item.uri)
        defaults.set(try? JSONEncoder().encode(bookSpeeds), forKey: "book.speeds")
    }

    var currentHasOwnSpeed: Bool { player.item.map { bookSpeeds.speed(of: $0.uri) != nil } ?? false }

    /// Switches the book playing between its own speed and the general one.
    func toggleOwnSpeed() {
        guard let item = player.item, item.mediaType == .audiobook else { return }
        if currentHasOwnSpeed {
            setOwnSpeed(nil, for: item)
            player.setSpeed(player.generalSpeedValue)
        } else {
            setOwnSpeed(playbackSpeed, for: item)
        }
    }

    /// Finds the audio: a download first, then the source's stream.
    private func source(of item: MediaItem) async throws -> PlaybackSource {
        if let record = downloads.record(for: item) {
            guard let parts = record.parts else { return PlaybackSource(url: downloads.fileURL(of: record)) }
            return PlaybackSource(parts: parts.map { PlaybackSource.Part(url: downloads.folder.appending(path: $0.fileName), start: $0.start) })
        }
        switch item.provider {
        case _ where books.serves(item): return try await books.source(of: item)
        case "plex": return try await plexMusic.source(of: item)
        case Subsonic.provider:
            guard let url = try subsonic.requireClient().streamURL(for: item) else { throw MediaError.unavailable }
            return PlaybackSource(url: url)
        case Jellyfin.provider:
            guard let url = try jellyfin.requireClient().streamURL(for: item) else { throw MediaError.unavailable }
            return PlaybackSource(url: url)
        case "abs": return try await books.source(of: item)
        case "radio":
            radio.played(item)
            guard let url = item.providerMappings.first?.url.flatMap(URL.init(string:)) else { throw MediaError.unavailable }
            return PlaybackSource(url: url)
        default:
            guard let url = item.downloadURL else { throw MediaError.unavailable }
            guard item.mediaType == .podcastEpisode else { return PlaybackSource(url: url) }
            let played = await Self.finalAddress(of: url)
            streamed[item.uri] = played
            Task { await loadChapters(of: item) }
            return PlaybackSource(url: played)
        }
    }

    /// The file an episode's stream ends up at; servers that insert ads hand out another one each time, so the player and the chapters must share it.
    @ObservationIgnored private var streamed: [String: URL] = [:]

    private nonisolated static func finalAddress(of url: URL) async -> URL {
        guard url.scheme == "https" || url.scheme == "http" else { return url }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        guard let (bytes, response) = try? await URLSession.shared.bytes(for: request) else { return url }
        bytes.task.cancel()
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status / 100 == 2, let final = response.url else { return url }
        return final
    }

    // MARK: Listening state

    static let speedChoices: [Double] = [0.8, 1, 1.2, 1.5, 1.75, 2]

    /// The newest known state: this iPhone's for podcasts, Audiobookshelf's for books.
    func playState(for item: MediaItem) -> PlayState {
        storedState(of: item) ?? item.playState
    }

    private func storedState(of item: MediaItem) -> PlayState? {
        switch item.provider {
        case LocalFeed.provider: feeds.state(of: item.uri)
        case "abs": books.state(of: item)
        case _ where books.serves(item): books.state(of: item)
        default: nil
        }
    }

    /// Play states for episode lists.
    var episodeStates: [String: PlayState] { feeds.states.states }

    /// Play states for book lists.
    var bookStates: [String: PlayState] { books.states }

    /// Listening state of an item; the item that plays right now follows the live position.
    func listeningState(of item: MediaItem) -> ListeningState {
        if isCurrent(item), let duration = item.duration, duration > 0, position > 0 {
            return .inProgress(min(position / duration, 1))
        }
        return item.listeningState(storedState(of: item))
    }

    func remainingSeconds(of item: MediaItem) -> Double? {
        if isCurrent(item), let duration = item.duration, duration > 0 { return max(0, duration - position) }
        return item.remainingSeconds(storedState(of: item))
    }

    /// A row restored at launch or an episode finished on another device may meanwhile be heard to the end.
    private func dropHeardFromPlayer() {
        guard let item = player.item, item.listeningState(storedState(of: item)).isFinished else { return }
        player.markedHeard(item.uri)
    }

    /// Marks every episode of a followed podcast as heard.
    func markAllPlayed(_ episodes: [MediaItem]) {
        let open = episodes.filter { $0.provider == LocalFeed.provider && !listeningState(of: $0).isFinished }
        guard !open.isEmpty else { return }
        feeds.setState(PlayState(resumePositionMs: 0, fullyPlayed: true), for: open.map(\.uri))
        for episode in open { player.markedHeard(episode.uri) }
        removeHeardDownloads()
    }

    func setPlayed(_ played: Bool, for item: MediaItem) {
        defer { if played { removeHeardDownloads() } }
        if played { player.markedHeard(item.uri) }
        let state = PlayState(resumePositionMs: 0, fullyPlayed: played)
        switch item.provider {
        case LocalFeed.provider: feeds.setState(state, for: item.uri)
        case "abs": books.record(item, seconds: 0, finished: played)
        case _ where books.serves(item): books.record(item, seconds: 0, finished: played)
        default: break
        }
    }

    /// Where an episode or book picks up: the start once heard to the end.
    /// Where an item picks up; an episode played from the top starts past its podcast's intro.
    private func resumePoint(of item: MediaItem) -> Double {
        let state = playState(for: item)
        let resume = state.fullyPlayed == true ? 0 : Double(state.resumePositionMs ?? 0) / 1000
        guard resume == 0, let intro = ownSettings(of: item)?.skipIntro, intro > 0 else { return resume }
        if let duration = item.duration, duration <= Double(intro) * 2 { return 0 }
        return Double(intro)
    }

    /// Ohne gespeicherten Hörstand nil, damit die gesicherte Stelle der Reihe gilt.
    private func knownResume(of item: MediaItem) -> Double? {
        guard let state = storedState(of: item) else { return nil }
        return state.fullyPlayed == true ? 0 : Double(state.resumePositionMs ?? 0) / 1000
    }

    /// The choices of the podcast an episode belongs to; nil for everything else.
    private func ownSettings(of item: MediaItem) -> PodcastSettings? {
        guard item.mediaType == .podcastEpisode, item.provider == LocalFeed.provider else { return nil }
        return podcastSettings[feeds.podcast(of: item).uri]
    }

    private func heard(_ item: MediaItem, seconds: Int, finished: Bool) {
        if finished, item.mediaType == .podcastEpisode { updateBadge() }
        if finished {
            ownHistory.finished(item)
            saveHistory()
            // While its last minutes still play the file stays; the later sweep takes it.
            if item.uri != player.item?.uri, let record = downloads.record(for: item), removal(of: record) == .whenHeard { downloads.remove(item) }
        }
        switch item.provider {
        case LocalFeed.provider:
            feeds.setState(PlayState(resumePositionMs: finished ? 0 : seconds * 1000, fullyPlayed: finished), for: item.uri)
        case "abs":
            books.record(item, seconds: seconds, finished: finished)
        case _ where books.serves(item):
            books.record(item, seconds: seconds, finished: finished)
        default: break
        }
    }

    // MARK: History

    /// Counts a start once per item until another one plays; a pause in between is the same listening.
    private func noteListening() {
        guard isPlaying else { return }
        guard let item = player.item, item.uri != lastHeardURI else { return }
        lastHeardURI = item.uri
        ownHistory.started(item)
        saveHistory()
    }

    /// What kind of listening is going on now, if anything plays.
    private var playingKind: ListeningLog.Kind? {
        guard isPlaying, let now = nowPlaying else { return nil }
        switch now.mediaType {
        case .audiobook: return .audiobook
        case .podcastEpisode: return .podcast
        case .radio: return .radio
        default: return .music
        }
    }

    /// Books the time since the last change; a clock keeps booking while something plays without changes.
    private func noteTime(at now: Date = .now) {
        if let since = listeningSince, now > since.date {
            listeningLog.add(from: since.date, to: now, kind: since.kind)
            if let item = since.item {
                // The same cap as the log: a long silence between two reports was no listening.
                let seconds = now.timeIntervalSince(max(since.date, now.addingTimeInterval(-ListeningLog.longestStep)))
                ownHistory.addListened(seconds, to: item.uri)
                books.noteListened(item, seconds: seconds, position: player.item?.uri == item.uri ? player.position : nil)
            }
        }
        let kind = playingKind
        listeningSince = kind.map { (now, $0, player.item) }
        if kind == nil {
            listeningClock?.cancel()
            listeningClock = nil
            saveLog()
            saveHistory()
        } else if listeningClock == nil {
            listeningClock = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled, let self else { return }
                    self.noteTime()
                    self.saveLog()
                    self.saveHistory()
                }
            }
        }
    }

    private func saveLog() {
        let log = listeningLog, file = logFile
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(log).write(to: file, options: .atomic)
        }
    }

    /// The figures above the history, with other players' time from the server.
    var listeningSummary: ListeningSummary {
        let elsewhere = books.listeningElsewhere
        return ListeningSummary(log: listeningLog, elsewhereDays: elsewhere?.days ?? [:], elsewhereTotal: elsewhere?.total ?? 0)
    }

    /// Only what this iPhone recorded for an item.
    func ownHistoryEntry(for uri: String) -> ListeningHistory.Entry? { ownHistory.entry(for: uri) }

    /// When each book was heard last, here or on the server; the series heard last leads "Continue Series".
    var bookLastHeard: [String: Date] {
        history.entries.reduce(into: books.serverLastHeard) { heard, entry in
            heard[entry.item.uri] = max(heard[entry.item.uri] ?? entry.lastPlayed, entry.lastPlayed)
        }
    }

    func removeFromHistory(_ uri: String) {
        ownHistory.remove(uri)
        forgotten[uri] = .now
        defaults.set(forgotten, forKey: "history.forgotten")
        saveHistory()
    }

    func clearHistory() {
        ownHistory.clear()
        forgotten = [:]
        forgottenAll = .now
        defaults.removeObject(forKey: "history.forgotten")
        defaults.set(forgottenAll, forKey: "history.forgottenAll")
        saveHistory()
    }

    private func updateHistory() {
        let forgotten = forgotten, all = forgottenAll
        history = ownHistory.merging(books.sessionsElsewhere.map(\.heard)) { uri in [forgotten[uri], all].compactMap { $0 }.max() }
    }

    private func saveHistory() {
        updateHistory()
        let history = ownHistory, file = historyFile
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(history).write(to: file, options: .atomic)
        }
    }

    // MARK: Cleaning up downloads

    func settings(of podcast: MediaItem) -> PodcastSettings { podcastSettings[podcast.uri] ?? PodcastSettings() }

    func setSettings(_ settings: PodcastSettings, of podcast: MediaItem) {
        podcastSettings[podcast.uri] = settings.isDefault ? nil : settings
        defaults.set(try? JSONEncoder().encode(podcastSettings), forKey: "podcasts.settings")
        removeHeardDownloads()
        downloadNewEpisodes()
        scheduleRefresh()
    }

    private func removal(of record: DownloadRecord) -> RemovalPolicy {
        switch record.item.mediaType {
        case .podcastEpisode:
            let podcast = record.podcast ?? feeds.podcast(of: record.item)
            return settings(of: podcast).removal(general: episodeRemoval)
        case .audiobook: return removesFinishedBooks ? .whenHeard : .never
        default: return .never
        }
    }

    /// Removes downloads heard to the end once their time has come; the one playing stays.
    func removeHeardDownloads() {
        var seen: [String: Date] = [:]
        for record in downloads.index.records where record.item.uri != player.item?.uri {
            let uri = record.item.uri
            guard listeningState(of: record.item).isFinished else { continue }
            let heard = history.entry(for: uri)?.lastFinished ?? heardSeen[uri] ?? .now
            if removal(of: record).isDue(finished: true, heard: heard) {
                downloads.remove(record.item)
            } else {
                seen[uri] = heard
            }
        }
        guard seen != heardSeen else { return }
        heardSeen = seen
        defaults.set(seen, forKey: "downloads.heardSeen")
    }

    // MARK: Chapters and sleep timer

    var currentChapters: [Chapter] {
        guard let item = player.item else { return [] }
        return chapters(of: item)
    }

    /// Chapters as fully known: a book's from its details, an episode's from its chapters file or audio.
    func chapters(of item: MediaItem) -> [Chapter] {
        switch item.provider {
        case "abs": (books.detailed(item) ?? item).details.chapters
        case _ where books.serves(item): (books.detailed(item) ?? item).details.chapters
        case LocalFeed.provider: episodeChapters.chapters(of: fresh(item))
        default: item.details.chapters
        }
    }

    /// The queue keeps an episode as it was added; the feed may have learned of a transcript since.
    func transcriptLink(of item: MediaItem) -> TranscriptLink? {
        item.transcriptLink ?? feeds.episode(uri: item.uri)?.transcriptLink
    }

    /// Where the audio of an episode with inserted ads plays what its transcript times describe.
    func transcriptShifts(of item: MediaItem) -> [TimeShift] {
        item.provider == LocalFeed.provider ? episodeChapters.shifts[fresh(item).uri] ?? [] : []
    }

    /// Looks for an episode's chapters once; the downloaded file is read where there is one.
    func loadChapters(of item: MediaItem) async {
        let item = fresh(item)
        let audio = downloads.record(for: item).map(downloads.fileURL(of:)) ?? streamed[item.uri] ?? item.downloadURL
        await episodeChapters.load(item, audio: audio)
    }

    func currentChapter() -> Chapter? { currentChapters.current(at: position) }

    /// The notes of the chapter playing now, where the episode keeps some for it.
    var currentChapterNotes: (chapter: Chapter, html: String)? {
        guard let item = player.item, item.mediaType == .podcastEpisode else { return nil }
        let chapters = currentChapters
        guard let index = chapters.index(at: position) else { return nil }
        let notes = chapterNotes(of: item, chapters: chapters)
        guard notes.indices.contains(index), let html = notes[index] else { return nil }
        return (chapters[index], html)
    }

    /// Counted once per launch, not again when another profile builds its model.
    private static var launchCounted = false
    @ObservationIgnored private var wasAway = false

    func appLaunched() {
        guard !Self.launchCounted else { return }
        Self.launchCounted = true
        appOpened()
    }

    private func appOpened() {
        feedback.opened()
        saveFeedback()
        askIfDue()
    }

    /// A due request waits while the player is open and comes when it closes.
    func askIfDue() {
        guard pendingAsk == nil, !showsNowPlaying else { return }
        pendingAsk = feedback.due(child: profile.isChild)
    }

    func asked(_ ask: FeedbackAsks.Ask) {
        feedback.asked(ask)
        saveFeedback()
        pendingAsk = nil
    }

    func answerSupport(_ answer: FeedbackAsks.Answer) {
        feedback.answered(answer)
        saveFeedback()
    }

    private func saveFeedback() {
        UserDefaults.standard.set(try? JSONEncoder().encode(feedback), forKey: "feedbackAsks")
    }

    /// Closes the player and shows the album, show or book of what plays.
    func open(_ origin: PlayingOrigin) {
        switch origin {
        case .album(let album): openingPage = album
        case .book(let book): openingPage = book
        case .podcast:
            guard let episode = player.entry?.item else { return }
            openingPage = feeds.podcast(of: episode)
        }
        showsNowPlaying = false
    }

    /// The full show notes with their links where the feed keeps them, else the short description.
    func showNotes(of item: MediaItem) -> String? {
        let item = fresh(item)
        return item.details.notes ?? item.details.description
    }

    /// An episode as the feed knows it now; the player and screens hold the copy from when they got it, perhaps before a refresh.
    private func fresh(_ item: MediaItem) -> MediaItem {
        item.provider == LocalFeed.provider ? feeds.episode(uri: item.uri) ?? item : item
    }

    /// Read once per episode and chapter list; the player's sheet asks again with every tick.
    @ObservationIgnored private var chapterNotesCache: [String: [String?]] = [:]

    /// Each chapter's part of the episode's show notes, where they keep one under its title.
    func chapterNotes(of item: MediaItem, chapters: [Chapter]) -> [String?] {
        let item = fresh(item)
        guard let html = item.details.notes, !chapters.isEmpty else { return [] }
        let key = ([item.uri] + chapters.map(\.name)).joined(separator: "\u{1F}")
        if let known = chapterNotesCache[key] { return known }
        let found = ChapterNotes.split(html, chapters: chapters)
        chapterNotesCache[key] = found
        return found
    }

    /// Jumps to a chapter; an item that is not playing yet starts there.
    func playChapter(_ chapter: Chapter, of item: MediaItem) {
        if isCurrent(item) {
            seek(to: chapter.start)
            if !isPlaying { transport(.play) }
            return
        }
        player.play([PhonePlayer.Entry(item)], from: chapter.start)
    }

    private(set) var sleepGoal: SleepTimerGoal?
    private(set) var sleepTimerEnd: Date?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    /// The timer that ran out last and when, to start it again on an early resume.
    @ObservationIgnored private var sleepEnded: (goal: SleepTimerGoal, at: Date)?

    private func restartSleepTimerIfDue() {
        guard sleepGoal == nil, PlaybackOption.sleepRestart, let ended = sleepEnded,
              SleepRestart.applies(endedAt: ended.at, resumedAt: .now) else { return }
        sleepEnded = nil
        // A chosen chapter lies behind; the next run counts to the end of the chapter playing then.
        if case .endOfChapterAt = ended.goal { return setSleepTimer(.endOfChapter) }
        setSleepTimer(ended.goal)
    }

    /// Pauses after a time, at the end of the chapter or of the item; it follows seeking and speed changes.
    func setSleepTimer(_ goal: SleepTimerGoal?) {
        sleepTask?.cancel()
        sleepGoal = goal
        sleepTimerEnd = nil
        player.fade = 1
        if goal != nil { sleepEnded = nil }
        guard let goal else { return }
        let started = Date.now
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.sleepGoal == goal else { return }
                let seconds: Int?
                if case .minutes(let minutes) = goal {
                    seconds = max(0, Int(started.addingTimeInterval(Double(minutes * 60)).timeIntervalSinceNow))
                } else {
                    seconds = goal.seconds(position: self.position, duration: self.player.duration, chapters: self.currentChapters, speed: self.playbackSpeed)
                }
                guard let seconds else {
                    self.sleepGoal = nil
                    return
                }
                self.sleepTimerEnd = Date.now.addingTimeInterval(Double(seconds))
                if PlaybackOption.sleepFade, self.isPlaying { self.player.fade = SleepFade.volume(secondsLeft: Double(seconds)) }
                if seconds <= 0 {
                    self.transport(.pause)
                    self.player.fade = 1
                    self.sleepGoal = nil
                    self.sleepTimerEnd = nil
                    self.sleepEnded = (goal, .now)
                    return
                }
                let fading = PlaybackOption.sleepFade && Double(seconds) <= SleepFade.length + 5
                try? await Task.sleep(for: .seconds(fading ? 1 : min(seconds, 5)))
            }
        }
    }

    // MARK: Downloads

    /// Whether an item can go onto the iPhone: episodes, books, Plex tracks.
    func canDownload(_ item: MediaItem) -> Bool {
        switch item.provider {
        case "plex": plex.isSignedIn
        case Subsonic.provider: subsonic.isConnected
        case Jellyfin.provider: jellyfin.isConnected
        case "abs": audiobookshelf.isConnected
        case "radio": false
        default: downloads.canDownload(item)
        }
    }

    @ObservationIgnored private var downloadQueue = DownloadQueue.load(from: ActiveProfile.defaults.data(forKey: "downloads.queue"))

    /// Waits for its turn; it shows as loading from now on.
    func download(_ item: MediaItem, collection: MediaItem?) {
        guard downloads.record(for: item) == nil, !downloadQueue.contains(item.uri) else { return }
        downloadQueue.add(item, collection: collection)
        downloads.prepare(item)
        startQueuedDownloads()
    }

    private func startQueuedDownloads() {
        // Ein Ladevorgang, der erst nach dem Profilwechsel antwortet, stößt hier nichts mehr an.
        guard !isShutDown else { return }
        for job in downloadQueue.startable() { start(job.item, collection: job.collection) }
        defaults.set(try? JSONEncoder().encode(downloadQueue), forKey: "downloads.queue")
    }

    private func downloadSettled(_ uri: String, _ outcome: DownloadOutcome) {
        guard downloadQueue.contains(uri) else { return }
        if let again = downloadQueue.settled(uri, outcome) { downloads.prepare(again) }
        startQueuedDownloads()
    }

    /// Picks the queue up again after a restart; downloads the system kept running report back on their own.
    private func resumeQueuedDownloads() {
        downloadQueue.restarted()
        for job in downloadQueue.waiting { downloads.prepare(job.item) }
        startQueuedDownloads()
    }

    private func start(_ item: MediaItem, collection: MediaItem?) {
        if downloads.record(for: item) != nil { return downloadSettled(item.uri, .done) }
        if downloads.isPending(item) { return }
        Task {
            do {
                switch item.provider {
                case _ where books.serves(item):
                    downloads.prepare(item)
                    let (full, parts) = try await books.downloadParts(of: item)
                    downloads.download(full, parts: parts)
                    if full.uri != item.uri { downloadSettled(item.uri, .done) }
                case "plex" where MusicSetting.smallerDownloads:
                    let request = try await plexMusic.smallerDownload(of: item)
                    // The transcoder streams without a length, so progress counts against its usual bitrate.
                    let estimate = item.duration.map { Int64($0 * MusicSetting.transcodedBytesPerSecond) }
                    downloads.download(item, podcast: collection, request: request, format: "mp3", estimate: estimate)
                case "plex":
                    let source = try await plexMusic.source(of: item)
                    downloads.download(item, podcast: collection, request: source.request, format: nil)
                case Subsonic.provider:
                    let client = try subsonic.requireClient()
                    let smaller = MusicSetting.smallerDownloads
                    guard let url = smaller ? client.transcodedURL(for: item) : client.streamURL(for: item) else { throw MediaError.unavailable }
                    let estimate = smaller ? item.duration.map { Int64($0 * MusicSetting.transcodedBytesPerSecond) } : nil
                    downloads.download(item, podcast: collection, request: URLRequest(url: url), format: smaller ? "mp3" : nil, estimate: estimate)
                case Jellyfin.provider:
                    let client = try jellyfin.requireClient()
                    let smaller = MusicSetting.smallerDownloads
                    guard let url = smaller ? client.transcodedURL(for: item) : client.streamURL(for: item) else { throw MediaError.unavailable }
                    let estimate = smaller ? item.duration.map { Int64($0 * MusicSetting.transcodedBytesPerSecond) } : nil
                    downloads.download(item, podcast: collection, request: URLRequest(url: url), format: smaller ? "mp3" : nil, estimate: estimate)
                case "abs":
                    downloads.prepare(item)
                    let (full, parts) = try await books.downloadParts(of: item)
                    downloads.download(full, parts: parts)
                    // The queue knows the book by the address it was asked for.
                    if full.uri != item.uri { downloadSettled(item.uri, .done) }
                default:
                    guard downloads.canDownload(item) else { throw MediaError.unavailable }
                    downloads.download(item, podcast: collection)
                }
            } catch {
                downloads.fail(item, error.localizedDescription)
            }
        }
    }

    /// Tracks of an album or playlist that are not on the iPhone yet.
    func tracksToDownload(_ tracks: [MediaItem]) -> [MediaItem] {
        tracks.filter { canDownload($0) && downloads.record(for: $0) == nil && !downloads.isDownloading($0) }
    }

    /// Finished tracks count whole, running ones by their share.
    func downloadShare(of tracks: [MediaItem]) -> Double {
        let loadable = tracks.filter { canDownload($0) || downloads.record(for: $0) != nil }
        guard !loadable.isEmpty else { return 0 }
        let sum = loadable.reduce(0.0) { total, track in
            if downloads.record(for: track) != nil { return total + 1 }
            return total + (downloads.progress[track.uri] ?? 0)
        }
        return sum / Double(loadable.count)
    }

    func downloadedBytes(of tracks: [MediaItem]) -> Int64 {
        tracks.reduce(Int64(0)) { $0 + (downloads.record(for: $1)?.bytes ?? 0) }
    }

    func downloadState(of tracks: [MediaItem]) -> (done: Int, loading: Int, total: Int) {
        let loadable = tracks.filter { canDownload($0) || downloads.record(for: $0) != nil }
        return (loadable.filter { downloads.record(for: $0) != nil }.count, loadable.filter { downloads.isDownloading($0) }.count, loadable.count)
    }

    /// Ratings given in this session, ahead of the lists that still carry the old value; 0 means cleared.
    private(set) var ratings: [String: Double] = [:]

    func rating(of item: MediaItem) -> Double? {
        let value = ratings[item.uri] ?? item.details.rating ?? 0
        return value > 0 ? value : nil
    }

    func canRate(_ item: MediaItem) -> Bool { ["plex", Subsonic.provider].contains(item.provider) && item.mediaType == .track }

    /// Stars from 1 to 5, nil to clear; Plex counts two points per star.
    func rate(_ item: MediaItem, stars: Int?) {
        let value = stars.map { Double($0 * 2) }
        Task {
            do {
                if item.provider == Subsonic.provider {
                    try await subsonic.requireClient().rate(item, stars: stars)
                } else {
                    try await plexMusic.rate(item, rating: value)
                }
                ratings[item.uri] = value ?? 0
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Track counts of albums and playlists once seen, because lists from the server often leave them out.
    private(set) var trackCounts: [String: Int] = ActiveProfile.defaults.dictionary(forKey: "music.trackCounts") as? [String: Int] ?? [:]

    func noteTracks(_ tracks: [MediaItem], of collection: MediaItem) {
        guard !tracks.isEmpty, trackCounts[collection.uri] != tracks.count else { return }
        trackCounts[collection.uri] = tracks.count
        defaults.set(trackCounts, forKey: "music.trackCounts")
    }

    /// Loads a whole album or playlist; the files come in the background.
    func downloadAll(_ tracks: [MediaItem], collection: MediaItem?) {
        if let collection { noteTracks(tracks, of: collection) }
        for track in tracksToDownload(tracks) { download(track, collection: collection) }
    }

    func removeDownloads(_ tracks: [MediaItem]) {
        for track in tracks { downloads.remove(track) }
    }

    /// Downloaded music, by the album or playlist it came with.
    var downloadedMusic: [DownloadedCollection] {
        let tracks = downloads.index.records.filter { $0.item.mediaType == .track }
        var order: [String] = []
        var groups: [String: [DownloadRecord]] = [:]
        for record in tracks {
            let key = record.podcast?.uri ?? record.item.album?.uri ?? record.item.album?.name ?? record.item.uri
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(record)
        }
        return order.map { key in
            let records = groups[key] ?? []
            return DownloadedCollection(id: key, collection: records.first?.podcast, records: DownloadedCollection.ordered(records))
        }
    }

    func playDownloaded(_ records: [DownloadRecord], startingAt start: Int = 0, shuffled: Bool = false) {
        guard !records.isEmpty else { return }
        play(records.map(\.item), startingAt: records[min(start, records.count - 1)].item, collection: records.first?.podcast, shuffle: shuffled)
    }

    // MARK: Lock screen, widget and shortcuts

    @ObservationIgnored private let lockScreen = NowPlayingCenter()
    @ObservationIgnored private var lastSnapshot: NowPlayingSnapshot?
    @ObservationIgnored private var widgetArtwork: (url: URL, data: Data)?

    /// The track whose similar ones were last asked for, so each end of the queue asks once.
    @ObservationIgnored private var autoplaySeed: String?

    /// When the last track of the queue starts, similar ones are added so the music goes on.
    private func continueWithSimilar() {
        guard MusicSetting.autoplay, player.repeatMode == .off, let seed = player.entry?.item, ["plex", Subsonic.provider, Jellyfin.provider].contains(seed.provider), seed.mediaType == .track,
              player.index == player.queue.count - 1, autoplaySeed != seed.uri else { return }
        autoplaySeed = seed.uri
        Task {
            guard let candidates = await similarTracks(to: seed), player.entry?.item.uri == seed.uri else { return }
            let picked = Autoplay.pick(candidates, after: seed, excluding: Set(player.queue.map(\.item.uri)))
            guard !picked.isEmpty else { return }
            PlaybackRecorder.shared.note(.app, "autoplay: \(picked.count) similar tracks")
            player.enqueue(picked.map { PhonePlayer.Entry($0) }, next: false)
        }
    }

    /// Without a source for similar tracks a Subsonic server answers none, so random ones from the library follow.
    func similarTracks(to seed: MediaItem) async -> [MediaItem]? {
        if seed.provider == Jellyfin.provider { return try? await jellyfin.client?.similarTracks(to: seed) }
        guard seed.provider == Subsonic.provider else { return try? await plexMusic.similarTracks(to: seed) }
        guard let client = subsonic.client else { return nil }
        if let similar = try? await client.similarTracks(to: seed), !similar.isEmpty { return similar }
        return try? await client.randomTracks()
    }

    /// The track heard since when, to tell its server once it counts.
    @ObservationIgnored private var scrobbling: (item: MediaItem, since: Date)?

    /// Reports a track as heard when the next one starts; the time counts from its start, pauses included.
    private func scrobbleChanged() {
        let current = player.item
        if let pending = scrobbling, pending.item.uri != current?.uri {
            scrobbling = nil
            if ScrobbleRule.counts(duration: pending.item.duration, heard: Date.now.timeIntervalSince(pending.since)) {
                scrobble(pending.item, at: pending.since)
            }
        }
        guard isPlaying, let current, current.mediaType == .track, scrobbling?.item.uri != current.uri else { return }
        scrobbling = (current, .now)
        listeningServices.playingNow(current)
    }

    private func scrobble(_ item: MediaItem, at date: Date) {
        listeningServices.heard(item, at: date)
        switch item.provider {
        case Subsonic.provider:
            guard let client = subsonic.client else { return }
            Task { try? await client.scrobble(item, at: date) }
        case Jellyfin.provider:
            guard let client = jellyfin.client else { return }
            Task { try? await client.markPlayed(item, at: date) }
        default: break
        }
    }

    private func playerChanged() {
        let emptied = wasActive && !player.isActive
        // Die App kann danach ohne Hintergrundwechsel enden; beim Profilwechsel ist die Reihe schon gesichert.
        if emptied || (wasPlaying && !player.isPlaying), !isShutDown { saveQueue() }
        if emptied { showsNowPlaying = false }
        wasPlaying = player.isPlaying
        wasActive = player.isActive
        scrobbleChanged()
        continueWithSimilar()
        noteListening()
        noteTime()
        if let item = player.item, item.mediaType == .podcastEpisode {
            Task { await loadChapters(of: item) }
        }
        updateLockScreen()
        publishSnapshot()
    }

    /// Lock screen and CarPlay: the chapter's clock where chosen, the book's time left in the second line.
    private func updateLockScreen() {
        guard let now = nowPlaying else { return lockScreen.update(nil, token: { _ in nil }) }
        var title = now.title, subtitle = now.subtitle, duration = now.duration, elapsed = position
        if now.isSpokenWord {
            if PlaybackOption.chapterClock, let clock = ChapterClock.at(position, chapters: currentChapters, duration: now.duration) {
                title = clock.name
                subtitle = now.title
                duration = clock.duration
                elapsed = clock.elapsed
            } else if now.mediaType == .podcastEpisode, let chapter = currentChapters.title(at: position) {
                subtitle = chapter
            }
            if PlaybackOption.lockRemaining, let whole = now.duration, whole > position {
                let left = formatSpan((whole - position) / max(playbackSpeed, 0.1))
                subtitle = [subtitle, String(localized: "\(left) left")].filter { !$0.isEmpty }.joined(separator: " · ")
            }
        }
        lockScreen.update(
            NowPlayingCenter.State(
                title: title, subtitle: subtitle, artwork: now.artwork, duration: duration,
                elapsed: elapsed, isPlaying: isPlaying, isSpokenWord: now.isSpokenWord,
                rate: now.isLive ? 1 : playbackSpeed, scrubbable: !now.isSpokenWord || PlaybackOption.lockScrubber
            ),
            token: { [weak self] in self?.token(for: $0) }
        )
    }

    private func remote(_ command: NowPlayingCenter.Command) {
        PlaybackRecorder.shared.note(.app, "remote command: \(command)")
        switch command {
        case .play: transport(.play)
        case .pause: transport(.pause)
        case .toggle: transport(.playPause)
        case .next: transport(.next)
        case .previous: transport(.previous)
        case .skip(let seconds): skip(seconds: seconds)
        case .seek(let target):
            // With chapter time the lock screen counts within the chapter.
            if PlaybackOption.chapterClock, nowPlaying?.isSpokenWord == true, let chapter = currentChapter() {
                seek(to: chapter.start + target)
            } else {
                seek(to: target)
            }
        }
    }

    private func intent(_ command: TransportCommand) {
        transport(command)
    }

    private func publishSnapshot() {
        let now = nowPlaying
        var snapshot = NowPlayingSnapshot(
            playerId: "phone", queueId: "phone", playerName: String(localized: "Listen Lounge"),
            title: now?.title, subtitle: now?.subtitle, state: isPlaying ? .playing : .paused,
            elapsed: position, duration: now?.duration
        )
        if let url = now?.artwork, widgetArtwork?.url == url { snapshot.artwork = widgetArtwork?.data }
        let visible = snapshot.differsVisibly(from: lastSnapshot)
        lastSnapshot = snapshot
        guard visible else { return }
        snapshot.save()
        reloadWidgets()
        if let url = now?.artwork, widgetArtwork?.url != url {
            Task { await loadWidgetArtwork(url) }
        }
    }

    private func loadWidgetArtwork(_ url: URL) async {
        guard let data = await ArtworkLoader.shared.data(for: url, token: token(for: url)),
              let small = ArtworkLoader.downscaled(data, maxPixels: 300) else { return }
        widgetArtwork = (url, small)
        guard var snapshot = lastSnapshot, nowPlaying?.artwork == url else { return }
        snapshot.artwork = small
        lastSnapshot = snapshot
        snapshot.save()
        reloadWidgets()
    }

    private func reloadWidgets() {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        if #available(iOS 18, *) {
            ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
        }
    }

    // MARK: Automatic downloads

    static let refreshTask = "de.godsapp.lampion.refresh"

    /// Starts the downloads of the newest episodes that are missing; the download session goes on in the background.
    func downloadNewEpisodes() {
        guard feeds.loaded else { return }
        for podcast in feeds.podcasts {
            let keep = settings(of: podcast).keep(general: autoDownloadCount)
            guard keep > 0 else { continue }
            let due = AutoDownload.due(
                feeds.episodes(of: podcast), keep: keep,
                isFinished: { [feeds] in $0.listeningState(feeds.state(of: $0.uri)).isFinished },
                isPresent: { [downloads] in downloads.record(for: $0) != nil || downloads.isDownloading($0) }
            )
            for episode in due where downloads.canDownload(episode) {
                downloads.download(episode, podcast: podcast, waitForWiFi: autoDownloadWiFiOnly)
            }
        }
    }

    /// Asks the system to wake the app now and then to look for new episodes.
    /// Posts what is new in the shows that asked for it.
    private func announceNewEpisodes() {
        EpisodeNotifications.shared.announce(
            podcasts: feeds.podcasts,
            episodes: { [feeds] in feeds.episodes(of: $0) },
            wants: { [podcastSettings] in podcastSettings[$0.uri]?.notify == true }
        )
    }

    func scheduleRefresh() {
        let notifies = podcastSettings.values.contains { $0.notify == true }
        guard notifies || autoDownloadCount > 0 || podcastSettings.values.contains(where: { ($0.keep ?? 0) > 0 }) else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTask)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
        request.earliestBeginDate = .now.addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// The system's wake-up: feeds first, the downloads start from there.
    func backgroundRefresh() async {
        scheduleRefresh()
        await feeds.refresh()
        updateBadge()
    }

    static let badgeKey = "podcasts.badge"

    /// The number of new episodes not yet heard on the app icon, where chosen; otherwise none.
    func updateBadge() {
        let count = UserDefaults.standard.bool(forKey: Self.badgeKey)
            ? EpisodeFeed.playlist(feeds.latestEpisodes, states: episodeStates).count : 0
        UNUserNotificationCenter.current().setBadgeCount(count)
    }

    // MARK: App life

    func scenePhaseChanged(_ phase: ScenePhase) {
        if phase != .inactive { PlaybackRecorder.shared.note(.app, phase == .active ? "in front" : "in the background") }
        if phase == .active, wasAway {
            wasAway = false
            appOpened()
        }
        if phase == .background {
            wasAway = true
            updateBadge()
            parentUnlocked = false
            cloud.flush()
            scheduleRefresh()
            noteTime()
            saveLog()
            saveQueue()
        }
        guard phase == .active else { return }
        removeHeardDownloads()
        Task { await books.deliverProgress() }
    }

    /// Opens a child's profile for the owner, with Face ID or the device code.
    func unlockForParents() async -> Bool {
        guard isLocked else { return true }
        parentUnlocked = await ProfileSession.ownerConfirms(String(localized: "Open the settings of the children's profile"))
        return parentUnlocked
    }

    /// Ends everything of this profile before another one takes over: playback, time, iCloud, downloads, lock screen.
    func shutDown() {
        isShutDown = true
        saveQueue()
        player.stop()
        noteTime()
        saveLog()
        listeningClock?.cancel()
        sleepTask?.cancel()
        cloud.flush()
        cloud.stop()
        // A feed fetch of this profile may still be running and would otherwise start its downloads.
        feeds.onEpisodes = nil
        downloads.onSettled = nil
        downloads.shutDown()
        lockScreen.update(nil, token: { _ in nil })
        lockScreen.unregister()
    }

    /// Drops the lists and covers kept on this device; the next visit loads them again.
    func clearCaches() async {
        await ArtworkLoader.shared.clear()
        clearLists()
    }

    func clearLists() {
        plexMusic.clear()
        music.clear()
        books.clear()
    }

    /// Bytes the stored lists take up.
    var listsSize: Int64 { books.cacheSize + music.cacheSize }

    /// What runs in the background right now, for the indicator at the top left.
    var backgroundWork: [BackgroundWork] {
        var work: [BackgroundWork] = []
        if let progress = books.detailsProgress {
            work.append(BackgroundWork(id: "details", title: "Saving book details", symbol: "book.closed", progress: progress.fraction, done: progress.done, total: progress.total))
        }
        if feeds.refreshing {
            let progress = feeds.progress
            work.append(BackgroundWork(id: "feeds", title: "Checking for new episodes", symbol: "mic", progress: progress?.fraction, done: progress?.done, total: progress?.total))
        }
        let loads = downloads.progress
        if !loads.isEmpty {
            work.append(BackgroundWork(id: "downloads", title: "Downloading", symbol: "arrow.down.circle", progress: loads.values.reduce(0, +) / Double(loads.count), done: nil, total: loads.count))
        }
        return work
    }
}

/// Display data for the current item.
struct NowPlaying: Equatable {
    let title: String
    let subtitle: String
    let artwork: URL?
    let duration: Double?
    let mediaType: MediaType
    /// The provider it comes from, such as plex, abs, feed or radio.
    let source: String

    /// Spoken-word items get skip buttons instead of next and previous.
    var isSpokenWord: Bool { mediaType == .audiobook || mediaType == .podcastEpisode }
    var isLive: Bool { mediaType == .radio }
}

extension PlaybackSource {
    /// The same address as a request, for downloads.
    var request: URLRequest {
        var request = URLRequest(url: url)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        return request
    }
}
