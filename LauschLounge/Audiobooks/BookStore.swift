import Foundation
import Observation
import UIKit
import LauschLoungeKit

/// The Audiobookshelf server and its sign-in; the key or the tokens stay in the keychain.
@MainActor
@Observable
final class AudiobookshelfLink {
    private(set) var server: URL?
    private(set) var isConnected: Bool
    /// The account the key belongs to.
    private(set) var userName: String?
    private(set) var reach = ServerReach.unknown

    @ObservationIgnored private let keychain = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.audiobookshelf"))
    // Festgehalten, weil eine Antwort des Servers erst nach einem Profilwechsel eintreffen kann.
    @ObservationIgnored private let defaults = ActiveProfile.defaults
    /// One for the whole link, so requests running side by side renew the tokens only once.
    @ObservationIgnored private var auth: AudiobookshelfAuth?
    private static let serverKey = "audiobookshelf.server"
    private static let userKey = "audiobookshelf.user"

    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        userName = ActiveProfile.defaults.string(forKey: Self.userKey)
        // Saved is saved: whether the key can be read just now is the check's business, not the setting's.
        isConnected = stored != nil
        keychain.allowWhileLocked()
    }

    /// Asks the server once, so the settings can say whether it answers.
    func check() async {
        guard let client else {
            reach = .noCredentials
            return
        }
        reach = .checking
        do {
            _ = try await client.userName()
            reach = .reachable
        } catch {
            reach = .failed(error)
        }
    }

    private var credentials: AudiobookshelfCredentials? { keychain.value.flatMap(AudiobookshelfCredentials.init(stored:)) }

    /// What a cover request carries: the key, or the access token as last renewed.
    var key: String? { credentials?.bearer }

    var usesKey: Bool { credentials?.isAPIKey ?? false }

    var client: AudiobookshelfClient? {
        guard let server, let credentials else { return nil }
        if case .apiKey(let key) = credentials { return AudiobookshelfClient(base: server, key: key) }
        return AudiobookshelfClient(base: server, auth: sharedAuth(server, credentials))
    }

    private func sharedAuth(_ server: URL, _ credentials: AudiobookshelfCredentials) -> AudiobookshelfAuth {
        if let auth { return auth }
        let keychain = keychain
        // The server takes a refresh token only once, so renewed tokens go to the keychain at once.
        let fresh = AudiobookshelfAuth(base: server, credentials: credentials) { keychain.save($0.stored) }
        auth = fresh
        return fresh
    }

    /// Whether an address belongs to this server, so the key goes nowhere else.
    func owns(_ url: URL) -> Bool {
        guard let server else { return false }
        return ServerAddress(baseURL: server).owns(url)
    }

    func imageURL(path: String) -> URL? {
        if let url = URL(string: path), url.scheme != nil { return url }
        return server?.appending(path: path)
    }

    /// Checks address and key with the server before keeping them; returns a message when it fails.
    func save(server address: String, key: String) async -> String? {
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.url(from: address) else { return String(localized: "This address does not look right.") }
        let name: String
        do {
            name = try await AudiobookshelfClient(base: url, key: cleanKey).userName()
        } catch MAError.invalidCredentials {
            return String(localized: "Audiobookshelf does not accept this key.")
        } catch {
            return error.localizedDescription
        }
        keep(.apiKey(cleanKey), server: url, name: name)
        return nil
    }

    /// Signs in with name and password; only the tokens are kept, never the password.
    func save(server address: String, user: String, password: String) async -> String? {
        let cleanUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.url(from: address) else { return String(localized: "This address does not look right.") }
        do {
            let signIn = try await AudiobookshelfClient.signIn(base: url, user: cleanUser, password: password)
            keep(signIn.credentials, server: url, name: signIn.userName.isEmpty ? cleanUser : signIn.userName)
        } catch {
            return error.localizedDescription
        }
        return nil
    }

    private static func url(from address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), url.host() != nil else { return nil }
        return url
    }

    private func keep(_ credentials: AudiobookshelfCredentials, server url: URL, name: String) {
        defaults.set(url.absoluteString, forKey: Self.serverKey)
        keychain.save(credentials.stored)
        auth = nil
        server = url
        isConnected = true
        reach = .reachable
        keepUserName(name)
    }

    /// Connections from before the name was kept learn it once.
    func loadUserName() async {
        guard isConnected, userName == nil, let client else { return }
        if let name = try? await client.userName() { keepUserName(name) }
    }

    private func keepUserName(_ name: String) {
        userName = name
        defaults.set(name, forKey: Self.userKey)
    }

    func remove() {
        if let server, let credentials, !credentials.isAPIKey {
            let leaving = sharedAuth(server, credentials)
            Task { await leaving.signOut() }
        }
        auth = nil
        keychain.save("")
        defaults.removeObject(forKey: Self.serverKey)
        defaults.removeObject(forKey: Self.userKey)
        server = nil
        userName = nil
        isConnected = false
        reach = .unknown
    }
}

/// The books, series and listening positions of Audiobookshelf; shown from disk at once, refreshed in the background.
@MainActor
@Observable
final class BookStore {
    private var absBooks: [MediaItem] = []
    private var absSeries: [AudiobookSeries] = []
    private var absContinue: [MediaItem] = []
    /// The books of Jellyfin and Plex, by provider.
    private var serverShelves: [String: ServerShelf] = [:]
    /// Media servers keep no list of what to continue, so leaving one out stays on this iPhone.
    private var serverHidden: Set<String> = []

    private var activeShelves: [ServerShelf] { servers.filter(\.isOn).compactMap { serverShelves[$0.provider] } }
    var books: [MediaItem] { absBooks + activeShelves.flatMap(\.books) }
    var series: [AudiobookSeries] { absSeries + activeShelves.flatMap(\.series) }
    // MARK: Shown server

    /// A server the audiobook tab can show on its own.
    struct Source: Hashable, Identifiable {
        /// Nil stands for every server together.
        let provider: String?
        let name: String
        var id: String { provider ?? "all" }

        static let all = Source(provider: nil, name: String(localized: "All Sources"))
    }

    /// The server picked at the top of the tab; nil or one no longer connected shows them all.
    var chosen: String? = ActiveProfile.defaults.string(forKey: "books.shown") {
        didSet { ActiveProfile.defaults.set(chosen, forKey: "books.shown") }
    }

    /// Every server with books, then all of them together in front when there are several.
    var sources: [Source] {
        let names = ["jellyfin": "Jellyfin", "plex": "Plex"]
        let real = (link.isConnected ? [Source(provider: AudiobookshelfClient.provider, name: "Audiobookshelf")] : [])
            + servers.filter(\.isOn).map { Source(provider: $0.provider, name: names[$0.provider] ?? $0.provider) }
        return real.count > 1 ? [.all] + real : real
    }

    var source: Source? {
        let all = sources
        return all.first { $0.provider != nil && $0.provider == chosen } ?? all.first
    }

    private func shown(_ items: [MediaItem]) -> [MediaItem] {
        guard let provider = source?.provider else { return items }
        return items.filter { $0.provider == provider }
    }

    var shownBooks: [MediaItem] { shown(books) }
    var shownSeries: [AudiobookSeries] {
        guard let provider = source?.provider else { return series }
        return series.filter { $0.books.first?.provider == provider }
    }
    var shownContinue: [MediaItem] { shown(continueListening) }
    var shownMostHeard: [MediaItem] { shown(mostHeard) }

    /// Audiobookshelf's own list, then the media servers' books in progress, the newest heard first.
    var continueListening: [MediaItem] {
        let shelves = activeShelves
        let lastPlayed = shelves.reduce(into: [String: Date]()) { $0.merge($1.lastPlayed) { a, _ in a } }
        let started = shelves.flatMap(\.books)
            .filter { !serverHidden.contains($0.uri) && states[$0.uri].map { !($0.fullyPlayed ?? false) && ($0.resumePositionMs ?? 0) > 0 } == true }
            .sorted { (lastPlayed[$0.uri] ?? .distantPast) > (lastPlayed[$1.uri] ?? .distantPast) }
        return absContinue + started
    }

    static let seriesKeepKey = "books.seriesKeepWeeks"
    /// Weeks a series stays on "Continue Series" without being heard; zero keeps it.
    var seriesKeepWeeks: Int { ActiveProfile.defaults.integer(forKey: Self.seriesKeepKey) }

    /// When each book was heard last, as the servers know it, for putting the series heard last first.
    var serverLastHeard: [String: Date] {
        var heard = activeShelves.reduce(into: [String: Date]()) { $0.merge($1.lastPlayed) { a, b in max(a, b) } }
        for (itemId, marks) in milestones {
            guard let date = [marks.started, marks.finished].compactMap({ $0 }).max() else { continue }
            let uri = Self.uri(of: itemId)
            heard[uri] = max(heard[uri] ?? date, date)
        }
        return heard
    }

    struct ServerShelf: Codable, Equatable {
        var books: [MediaItem] = []
        var series: [AudiobookSeries] = []
        var lastPlayed: [String: Date] = [:]
    }
    /// Listenings on other players, for the history.
    private(set) var sessions: [AudiobookshelfClient.Session] = []
    @ObservationIgnored var onSessions: (() -> Void)?
    /// When each book was first started and last heard to the end, on any player; by item id.
    private(set) var milestones: [String: Milestones] = [:]
    struct Milestones: Codable, Equatable {
        var started: Date?
        var finished: Date?
    }
    /// Time heard on other players of the server.
    private(set) var listeningStats: AudiobookshelfClient.ListeningStats?
    /// Series taken out of "Continue Series", as the server keeps them.
    private(set) var hiddenSeries: Set<String> = []
    private(set) var loading = false
    private(set) var loaded = false
    private(set) var error: String?
    /// Positions by item URI: the server's, overlaid by what this iPhone heard and has not delivered yet.
    private(set) var states: [String: PlayState] = [:]

    @ObservationIgnored private let link: AudiobookshelfLink
    @ObservationIgnored private let jellyfin: JellyfinLink
    // Festgehalten, weil Zustellungen nach einem Profilwechsel weiterlaufen und sonst ins neue Profil schrieben.
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private(set) var servers: [any BookServer] = []
    @ObservationIgnored private var serversRefreshed: Date?
    @ObservationIgnored private var library: String?
    @ObservationIgnored private var refreshed: Date?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Positions heard here and not yet sent, so a dead spot on the road loses nothing.
    @ObservationIgnored private var pending: [String: PendingProgress] = [:]
    /// Listening sessions for Audiobookshelf, kept until the server has them.
    @ObservationIgnored private var keeper = SessionKeeper()
    @ObservationIgnored private var sendingSessions = false
    @ObservationIgnored private var full: [String: AudiobookshelfClient.Book] = [:]
    @ObservationIgnored private let cache: DiskCache
    // Kept outside the caches folder, so the system does not throw it away when space runs low.
    @ObservationIgnored private let shelf: DiskCache
    @ObservationIgnored private var detailsTask: Task<Void, Never>?
    /// Das Lesen der gesicherten Bücher beim Start; `detailsTask` hängt später Abrufe vom Server an.
    @ObservationIgnored private var storedBooks: Task<Void, Never>?
    @ObservationIgnored private var renewed: Set<String> = []
    @ObservationIgnored private var saving: Task<Void, Never>?
    /// How far storing every book's chapters and files has got, while it runs.
    private(set) var detailsProgress: SyncProgress?

    private let freshness: TimeInterval = 15 * 60

    struct PendingProgress: Codable {
        let itemId: String
        let seconds: Double
        let duration: Double
        let finished: Bool
        /// Missing in positions kept before media servers' books came along; those are Audiobookshelf's.
        var provider: String?
        /// Wann hier gehört wurde; fehlt bei Ständen von vor dem Zeitvergleich mit dem Server.
        var at: Date?
    }

    init(link: AudiobookshelfLink, jellyfin: JellyfinLink, plex: PlexLink, plexMusic: PlexMusicStore) {
        self.link = link
        self.jellyfin = jellyfin
        let defaults = ActiveProfile.defaults
        self.defaults = defaults
        servers = [JellyfinBooks(link: jellyfin) { link.isConnected }, PlexBooks(link: plex, store: plexMusic)]
        let base = ActiveProfile.caches
        cache = DiskCache(directory: base.appending(path: "\(DataFolder.name)/Audiobookshelf", directoryHint: .isDirectory))
        let support = ActiveProfile.support
        shelf = DiskCache(directory: support.appending(path: "\(DataFolder.name)/Audiobookshelf", directoryHint: .isDirectory))
        absBooks = cache.load([MediaItem].self, key: "books") ?? []
        absSeries = cache.load([AudiobookSeries].self, key: "series") ?? []
        absContinue = cache.load([MediaItem].self, key: "continue") ?? []
        for server in servers {
            serverShelves[server.provider] = cache.load(ServerShelf.self, key: Self.shelfKey(server.provider))
        }
        serverHidden = cache.load(Set<String>.self, key: "jellyfinHidden") ?? []
        hiddenSeries = cache.load(Set<String>.self, key: "hiddenSeries") ?? []
        sessions = cache.load([AudiobookshelfClient.Session].self, key: "sessions") ?? []
        listeningStats = cache.load(AudiobookshelfClient.ListeningStats.self, key: "listeningStats")
        milestones = cache.load([String: Milestones].self, key: "milestones") ?? [:]
        states = cache.load([String: PlayState].self, key: "states") ?? [:]
        pending = Self.loadPending(from: defaults)
        keeper = defaults.data(forKey: Self.sessionsKey).flatMap { try? JSONDecoder().decode(SessionKeeper.self, from: $0) } ?? SessionKeeper()
        loaded = !books.isEmpty
        let shelf = shelf
        // Thousands of books take a moment to read, so it happens off the main thread.
        let reading = Task {
            let stored = await Task.detached(priority: .utility) {
                shelf.load([String: AudiobookshelfClient.Book].self, key: "books") ?? [:]
            }.value
            full.merge(stored) { current, _ in current }
        }
        detailsTask = reading
        storedBooks = reading
    }

    // MARK: Loading

    /// The load belongs to the store, so leaving the screen does not cut it off halfway.
    func load(force: Bool = false) async {
        if let loadTask { return await loadTask.value }
        guard link.client != nil || servers.contains(where: \.isOn) else { return }
        guard force || refreshed.map({ Date.now.timeIntervalSince($0) > freshness }) ?? true else { return }
        let task = Task { await fetch() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func fetch() async {
        loading = true
        defer { loading = false }
        await deliverProgress()
        let fromServers = await fetchServers()
        guard let client = link.client else {
            if fromServers { refreshed = .now }
            return
        }
        do {
            let library = try await libraryId(client)
            let progress = try await client.mediaProgress()
            async let allBooks = client.allBooks(library: library, progress: progress)
            async let allSeries = client.allSeries(library: library, progress: progress)
            async let started = client.continueListening()
            async let hidden = client.hiddenSeries()
            async let heard = client.listeningSessions()
            // Was der Server jetzt von diesem Gerät hat, steckt in seinen Zahlen; später Gebuchtes noch nicht.
            let counted = keeper.ownDays
            async let stats = client.listeningStats()
            let (books, series, started2) = try await (allBooks, allSeries, (try? started) ?? [])
            if let hidden = try? await hidden { keepHidden(hidden) }
            if let heard = try? await heard, heard != sessions {
                sessions = heard
                cache.save(heard, key: "sessions")
                onSessions?()
            }
            if let stats = try? await stats {
                keeper.statsFetched(holding: counted)
                saveSessions()
                if stats != listeningStats {
                    listeningStats = stats
                    cache.save(stats, key: "listeningStats")
                }
            }
            absBooks = books
            absSeries = series
            absContinue = started2
            apply(progress)
            loaded = true
            error = nil
            refreshed = .now
            cache.save(books, key: "books")
            cache.save(series, key: "series")
            cache.save(started2, key: "continue")
            storeDetails()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Only the listening positions, for a quick refresh when the app comes back.
    func refreshProgress() async {
        await deliverProgress()
        if serversRefreshed.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true { await fetchServers() }
        guard let client = link.client else { return }
        guard let progress = try? await client.mediaProgress() else { return }
        apply(progress)
        if let started = try? await client.continueListening() {
            absContinue = started
            cache.save(started, key: "continue")
        }
        if let hidden = try? await client.hiddenSeries() { keepHidden(hidden) }
    }

    /// Takes a series out of "Continue Series" or brings it back; shown at once, undone if the server says no.
    func setHidden(_ series: AudiobookSeries, _ hidden: Bool) async {
        guard let client = link.client else { return }
        let before = hiddenSeries
        if hidden { hiddenSeries.insert(series.id) } else { hiddenSeries.remove(series.id) }
        do {
            keepHidden(try await client.setSeries(series.id, hidden: hidden))
            error = nil
        } catch {
            hiddenSeries = before
            self.error = error.localizedDescription
        }
    }

    /// Books listened to longest on any player of the server, most first.
    var mostHeard: [MediaItem] {
        let ranked = sessions.mostHeard().prefix(20)
        guard !ranked.isEmpty else { return [] }
        let byId = Dictionary(books.map { ($0.itemId, $0) }, uniquingKeysWith: { a, _ in a })
        return ranked.compactMap { byId[$0.itemId] }
    }

    /// This book's sessions on other players, newest first.
    func sessions(of book: MediaItem) -> [AudiobookshelfClient.Session] {
        sessionsElsewhere.filter { $0.libraryItemId == book.itemId }.sorted { $0.startedAt > $1.startedAt }
    }

    /// The server's sessions without this device's, which the own history counts already.
    var sessionsElsewhere: [AudiobookshelfClient.Session] { sessions.filter { !keeper.isOwn($0.id) } }

    /// Time heard on other players, by day and in all: the server's figures less this device's sessions.
    var listeningElsewhere: AudiobookshelfClient.ListeningStats? { listeningStats?.without(keeper.countedDays) }

    func series(of book: MediaItem) -> AudiobookSeries? { series.first { $0.books.contains { $0.uri == book.uri } } }

    private func keepHidden(_ hidden: Set<String>) {
        hiddenSeries = hidden
        cache.save(hidden, key: "hiddenSeries")
    }

    private func libraryId(_ client: AudiobookshelfClient) async throws -> String {
        if let library { return library }
        guard let first = try await client.libraries().first else { throw MAError.server(code: 0, details: String(localized: "Audiobookshelf has no audiobook library.")) }
        library = first.id
        return first.id
    }

    private func apply(_ progress: [String: AudiobookshelfClient.Progress]) {
        var next = states.filter { !$0.key.hasPrefix(AudiobookshelfClient.provider + "://") }
        for (id, entry) in progress {
            next[Self.uri(of: id)] = PlayState(resumePositionMs: entry.resumePositionMs, fullyPlayed: entry.isFinished)
        }
        for entry in pending.values where entry.provider ?? AudiobookshelfClient.provider == AudiobookshelfClient.provider {
            next[Self.uri(of: entry.itemId)] = PlayState(resumePositionMs: Int(entry.seconds * 1000), fullyPlayed: entry.finished)
        }
        states = next
        cache.save(next, key: "states")
        let marks = progress.compactMapValues { entry in
            entry.started == nil && entry.finished == nil ? nil : Milestones(started: entry.started, finished: entry.isFinished ? entry.finished : nil)
        }
        if marks != milestones {
            milestones = marks
            cache.save(marks, key: "milestones")
        }
    }

    /// The server's books for the whole text, and with several words those of the longest word that hold them all.
    func search(_ query: String) async -> [MediaItem] {
        let words = SearchQuery(query)
        let fromServers = words.filter(activeShelves.flatMap(\.books))
        guard let client = link.client, let library = try? await libraryId(client) else { return fromServers }
        async let whole = try? await client.search(library: library, query: query).books
        var books = await whole ?? []
        if let word = words.serverWord, let wider = try? await client.search(library: library, query: word).books {
            let known = Set(books.map(\.uri))
            books += words.filter(wider).filter { !known.contains($0.uri) }
        }
        return books + fromServers
    }

    /// The book with chapters and files; lists carry only the short form. A stored copy answers at once and is renewed once per launch.
    func book(_ item: MediaItem) async throws -> AudiobookshelfClient.Book {
        if let server = server(of: item) { return try await serverBook(item, from: server) }
        if let known = full[item.uri] {
            if let client = link.client, renewed.insert(item.uri).inserted {
                Task {
                    guard let fresh = try? await client.book(itemId: item.itemId), fresh != full[item.uri] else { return }
                    full[item.uri] = fresh
                    saveDetails()
                }
            }
            return known
        }
        guard let client = link.client else { throw MAError.authenticationFailed }
        let book = try await client.book(itemId: item.itemId)
        full[item.uri] = book
        renewed.insert(item.uri)
        saveDetails()
        return book
    }

    /// Fetches chapters and files of every book not yet on the device, a hundred at a time.
    private func storeDetails() {
        guard detailsProgress == nil else { return }
        guard let client = link.client else { return storeServerDetails() }
        let previous = detailsTask
        detailsTask = Task {
            await previous?.value
            let missing = absBooks.filter { full[$0.uri] == nil }.map(\.itemId)
            guard !missing.isEmpty else { return }
            detailsProgress = SyncProgress(total: missing.count)
            defer { detailsProgress = nil }
            for start in stride(from: 0, to: missing.count, by: Self.batch) {
                guard !Task.isCancelled else { break }
                let ids = Array(missing[start..<min(start + Self.batch, missing.count)])
                guard let found = try? await client.books(itemIds: ids) else { break }
                for book in found where full[book.item.uri] == nil { full[book.item.uri] = book }
                detailsProgress?.done = min(start + ids.count, missing.count)
                if (start / Self.batch) % 5 == 4 { saveDetails() }
            }
            saveDetails()
            storeServerDetails()
        }
    }

    private static let batch = 100

    /// Written off the main thread; the whole shelf is tens of megabytes.
    private func saveDetails() {
        let snapshot = full
        let shelf = shelf
        let previous = saving
        // One write after the other, so an older copy never lands last.
        saving = Task.detached(priority: .utility) {
            await previous?.value
            shelf.save(snapshot, key: "books")
        }
    }

    /// The full item once it was opened or played, for its chapters.
    func detailed(_ item: MediaItem) -> MediaItem? { full[item.uri]?.item }

    // MARK: Media servers

    /// Jellyfin's books are on unless switched off; with Audiobookshelf connected they start off, so books do not show twice.
    var usesJellyfin: Bool { server(Jellyfin.provider)?.isOn ?? false }

    func setUsesJellyfin(_ on: Bool) {
        jellyfin.audiobooks = on
        serverSwitched(Jellyfin.provider)
    }

    /// Loads a server's books once switched on, and drops them once switched off.
    func serverSwitched(_ provider: String) {
        guard let server = server(provider) else { return }
        if server.isOn {
            Task { await load(force: true) }
        } else {
            serverShelves[provider] = nil
            cache.save(ServerShelf(), key: Self.shelfKey(provider))
            loaded = !books.isEmpty
        }
    }

    /// Whether the book belongs to a media server that is switched on.
    func serves(_ item: MediaItem) -> Bool { item.mediaType == .audiobook && server(of: item) != nil }

    private func server(_ provider: String) -> (any BookServer)? { servers.first { $0.provider == provider } }

    private func server(of item: MediaItem) -> (any BookServer)? {
        guard item.mediaType == .audiobook, let server = server(item.provider), server.isOn else { return nil }
        return server
    }

    /// The first key stays what it was when only Jellyfin had books, so its shelf survives the update.
    private static func shelfKey(_ provider: String) -> String { provider == Jellyfin.provider ? "jellyfin" : "shelf-\(provider)" }

    private static func uri(_ provider: String, _ itemId: String) -> String { "\(provider)://audiobook/\(itemId)" }

    /// Returns whether any server answered.
    @discardableResult
    private func fetchServers() async -> Bool {
        var answered = false
        for server in servers where server.isOn {
            if await fetch(server) { answered = true }
        }
        if answered { serversRefreshed = .now }
        return answered
    }

    private func fetch(_ server: any BookServer) async -> Bool {
        let provider = server.provider
        do {
            guard let found = try await server.shelf() else {
                serverShelves[provider] = ServerShelf()
                return true
            }
            var next = states.filter { !$0.key.hasPrefix(provider + "://") }
            var lastPlayed: [String: Date] = [:]
            for (uri, progress) in found.progress {
                next[uri] = PlayState(resumePositionMs: progress.finished ? 0 : Int(progress.seconds * 1000), fullyPlayed: progress.finished)
                if let date = progress.lastPlayed { lastPlayed[uri] = date }
            }
            for entry in pending.values where entry.provider == provider {
                next[Self.uri(provider, entry.itemId)] = PlayState(resumePositionMs: Int(entry.seconds * 1000), fullyPlayed: entry.finished)
            }
            states = next
            cache.save(next, key: "states")
            for book in found.books where full[book.item.uri]?.audioFiles.map(\.ino) != book.audioFiles.map(\.ino) {
                full[book.item.uri] = book
            }
            let shelf = ServerShelf(books: found.books.map(\.item), series: found.series, lastPlayed: lastPlayed)
            if shelf != serverShelves[provider] {
                serverShelves[provider] = shelf
                cache.save(shelf, key: Self.shelfKey(provider))
            }
            loaded = true
            error = nil
            storeDetails()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func serverBook(_ item: MediaItem, from server: any BookServer) async throws -> AudiobookshelfClient.Book {
        // Direkt nach dem Start sind die gesicherten Bücher noch nicht gelesen; ohne Warten gälte das Buch als nicht spielbar.
        if full[item.uri] == nil { await storedBooks?.value }
        guard let known = full[item.uri] else { throw MediaError.unavailable }
        guard server.needsDetails(known) else { return known }
        guard let fresh = try await server.detailed([known]).first else { return known }
        full[item.uri] = fresh
        saveDetails()
        return fresh
    }

    /// Narrators, chapters and file sizes of the servers' books that send them in bulk, a hundred at a time.
    private func storeServerDetails() {
        guard detailsProgress == nil else { return }
        let bulk = servers.filter { $0.isOn && $0.detailsInBulk }
        guard !bulk.isEmpty else { return }
        let previous = detailsTask
        detailsTask = Task {
            await previous?.value
            for server in bulk {
                let missing = (serverShelves[server.provider]?.books ?? []).compactMap { full[$0.uri] }.filter(server.needsDetails)
                guard !missing.isEmpty else { continue }
                detailsProgress = SyncProgress(total: missing.count)
                defer { detailsProgress = nil }
                for start in stride(from: 0, to: missing.count, by: Self.batch) {
                    guard !Task.isCancelled else { break }
                    let batch = Array(missing[start..<min(start + Self.batch, missing.count)])
                    guard let found = try? await server.detailed(batch) else { break }
                    for book in found { full[book.item.uri] = book }
                    detailsProgress?.done = min(start + batch.count, missing.count)
                    if (start / Self.batch) % 5 == 4 { saveDetails() }
                }
                saveDetails()
            }
        }
    }

    private func discardServerProgress(_ item: MediaItem, on server: any BookServer) async {
        guard let book = full[item.uri] else { return }
        let before = (states[item.uri], pending[item.itemId])
        pending[item.itemId] = nil
        savePending()
        states[item.uri] = PlayState(resumePositionMs: 0, fullyPlayed: false)
        do {
            try await server.discardProgress(of: book)
            error = nil
        } catch {
            states[item.uri] = before.0
            pending[item.itemId] = before.1
            savePending()
            self.error = error.localizedDescription
        }
    }

    // MARK: Playing

    /// The book's files as one stream; a book in several files plays them in a row.
    func source(of item: MediaItem) async throws -> PlaybackSource {
        if let server = server(of: item) {
            let book = try await book(item)
            let tracks = AudiobookshelfClient.streamTracks(book.audioFiles)
            let files = Dictionary(book.audioFiles.map { ($0.ino, $0) }, uniquingKeysWith: { first, _ in first })
            guard !tracks.isEmpty else { throw MediaError.unavailable }
            let urls = try await server.fileURLs(try tracks.map { guard let file = files[$0.ino] else { throw MediaError.unavailable }; return file })
            return PlaybackSource(parts: zip(tracks, urls).map { PlaybackSource.Part(url: $1, start: $0.startOffset) })
        }
        // The address carries the token for as long as the player reads from it.
        guard let client = try await link.client?.authorized(lasting: AudiobookshelfClient.longUse) else { throw MAError.authenticationFailed }
        let tracks = AudiobookshelfClient.streamTracks(try await book(item).audioFiles)
        guard !tracks.isEmpty else { throw MediaError.unavailable }
        return PlaybackSource(parts: tracks.map {
            PlaybackSource.Part(url: client.streamURL(itemId: item.itemId, ino: $0.ino), start: $0.startOffset)
        })
    }

    /// What a download needs: the full item and every file with where it begins in the book.
    func downloadParts(of item: MediaItem) async throws -> (MediaItem, [(request: URLRequest, format: String, start: Double)]) {
        if let server = server(of: item) {
            let book = try await book(item)
            let tracks = AudiobookshelfClient.streamTracks(book.audioFiles)
            let files = Dictionary(book.audioFiles.map { ($0.ino, $0) }, uniquingKeysWith: { first, _ in first })
            guard !tracks.isEmpty else { throw MediaError.unavailable }
            let ordered = try tracks.map { guard let file = files[$0.ino] else { throw MediaError.unavailable }; return file }
            let urls = try await server.fileURLs(ordered)
            return (book.item, zip(zip(tracks, ordered), urls).map { pair, url in
                (URLRequest(url: url, timeoutInterval: 120), pair.1.ext, pair.0.startOffset)
            })
        }
        guard let client = try await link.client?.authorized(lasting: AudiobookshelfClient.longUse) else { throw MAError.authenticationFailed }
        let book = try await book(item)
        let tracks = AudiobookshelfClient.streamTracks(book.audioFiles)
        guard !tracks.isEmpty else { throw MediaError.unavailable }
        let files = Dictionary(book.audioFiles.map { ($0.ino, $0) }, uniquingKeysWith: { first, _ in first })
        let parts = try tracks.map { track in
            guard let file = files[track.ino] else { throw MediaError.unavailable }
            return (client.downloadRequest(itemId: item.itemId, file: file), file.ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")), track.startOffset)
        }
        return (book.item, parts)
    }

    // MARK: Listening positions

    func state(of item: MediaItem) -> PlayState? { states[item.uri] }

    /// Keeps what was heard and sends it to the server; it stays queued until the server has it.
    func record(_ item: MediaItem, seconds: Int, finished: Bool) {
        let duration = item.duration ?? full[item.uri]?.item.duration ?? 0
        pending[item.itemId] = PendingProgress(itemId: item.itemId, seconds: finished ? duration : Double(seconds), duration: duration, finished: finished, provider: item.provider, at: .now)
        if server(of: item) != nil {
            if serverHidden.remove(item.uri) != nil { cache.save(serverHidden, key: "jellyfinHidden") }
            serverShelves[item.provider]?.lastPlayed[item.uri] = .now
        }
        states[item.uri] = PlayState(resumePositionMs: finished ? 0 : seconds * 1000, fullyPlayed: finished)
        // Once delivered, the pending entry goes; without this the next launch starts from the last server refresh.
        cache.save(states, key: "states")
        if finished { dropFromContinueListening(item) }
        savePending()
        Task { await deliverProgress() }
    }

    /// Takes a book out of "Continue Listening" and keeps its position; it comes back once listened to again.
    func hideFromContinueListening(_ item: MediaItem) async {
        if server(of: item) != nil {
            serverHidden.insert(item.uri)
            cache.save(serverHidden, key: "jellyfinHidden")
            return
        }
        guard let client = link.client else { return }
        let before = absContinue
        dropFromContinueListening(item)
        do {
            // A position not yet delivered would bring the book straight back.
            await deliverProgress()
            try await client.hideFromContinueListening(itemId: item.itemId)
            error = nil
        } catch {
            absContinue = before
            cache.save(before, key: "continue")
            self.error = error.localizedDescription
        }
    }

    /// Forgets the position in a book, here and on the server.
    func discardProgress(_ item: MediaItem) async {
        if let server = server(of: item) { return await discardServerProgress(item, on: server) }
        guard let client = link.client else { return }
        let before = (absContinue, states[item.uri], pending[item.itemId])
        pending[item.itemId] = nil
        savePending()
        states[item.uri] = PlayState(resumePositionMs: 0, fullyPlayed: false)
        cache.save(states, key: "states")
        dropFromContinueListening(item)
        do {
            try await client.discardProgress(itemId: item.itemId)
            error = nil
        } catch {
            absContinue = before.0
            cache.save(before.0, key: "continue")
            states[item.uri] = before.1
            pending[item.itemId] = before.2
            savePending()
            self.error = error.localizedDescription
        }
    }

    private func dropFromContinueListening(_ item: MediaItem) {
        guard absContinue.contains(where: { $0.uri == item.uri }) else { return }
        absContinue.removeAll { $0.uri == item.uri }
        cache.save(absContinue, key: "continue")
    }

    /// Books time heard of an Audiobookshelf book into its listening session on the server.
    func noteListened(_ item: MediaItem, seconds: Double, position: Double?) {
        guard item.provider == AudiobookshelfClient.provider, seconds > 0 else { return }
        let stored = full[item.uri]
        let book = SessionKeeper.Book(
            itemId: item.itemId, libraryId: stored?.libraryId, title: item.name,
            author: item.authors.joined(separator: ", "), duration: item.duration ?? stored?.item.duration ?? 0
        )
        let at = position ?? states[item.uri].map { Double($0.resumePositionMs ?? 0) / 1000 } ?? 0
        keeper.heard(seconds, of: book, at: at, finished: states[item.uri]?.fullyPlayed == true)
        saveSessions()
        Task { await deliverSessions() }
    }

    func deliverSessions() async {
        let unsent = keeper.unsent
        guard !sendingSessions, !unsent.isEmpty, let client = link.client else { return }
        sendingSessions = true
        defer { sendingSessions = false }
        guard let answer = try? await client.syncLocalSessions(unsent, device: device) else { return }
        keeper.synced(answer.taken, refused: answer.refused, sent: unsent)
        saveSessions()
    }

    private static let sessionsKey = "audiobookshelf.localSessions"
    private static let deviceKey = "audiobookshelf.deviceId"

    private func saveSessions() {
        defaults.set(try? JSONEncoder().encode(keeper), forKey: Self.sessionsKey)
    }

    /// The server lists this installation's sessions under one device.
    private var device: AudiobookshelfClient.Device {
        let id = defaults.string(forKey: Self.deviceKey) ?? {
            let id = UUID().uuidString.lowercased()
            defaults.set(id, forKey: Self.deviceKey)
            return id
        }()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return AudiobookshelfClient.Device(id: id, clientVersion: version, model: UIDevice.current.model)
    }

    func deliverProgress() async {
        await deliverSessions()
        for entry in pending.values {
            do {
                if let provider = entry.provider, provider != AudiobookshelfClient.provider {
                    guard let server = server(provider), let book = full[Self.uri(provider, entry.itemId)] else { continue }
                    try await server.saveProgress(of: book, seconds: entry.seconds, finished: entry.finished)
                } else {
                    guard let client = link.client else { continue }
                    if ProgressDelivery.needsCheck(heardAt: entry.at, now: .now), let server = try await client.progress(itemId: entry.itemId) {
                        let updated = server.lastUpdate.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                        if ProgressDelivery.isOutdated(heardAt: entry.at, serverUpdated: updated) {
                            giveWay(entry, to: server)
                            continue
                        }
                    }
                    try await client.updateProgress(itemId: entry.itemId, currentTime: entry.seconds, duration: entry.duration, isFinished: entry.finished)
                }
                if pending[entry.itemId]?.seconds == entry.seconds { pending[entry.itemId] = nil }
            } catch {
                // Ein ausdrückliches Nein käme bei jedem Versuch wieder; alles andere wartet weiter.
                if ProgressDelivery.isRefused(error), pending[entry.itemId]?.seconds == entry.seconds { pending[entry.itemId] = nil }
                continue
            }
        }
        savePending()
    }

    /// Der Server hat seit dem Hören hier einen neueren Stand bekommen; der wartende geht nicht mehr hinaus.
    private func giveWay(_ entry: PendingProgress, to server: AudiobookshelfClient.Progress) {
        guard pending[entry.itemId]?.seconds == entry.seconds else { return }
        pending[entry.itemId] = nil
        states[Self.uri(of: entry.itemId)] = PlayState(resumePositionMs: server.resumePositionMs, fullyPlayed: server.isFinished)
        cache.save(states, key: "states")
    }

    private static let pendingKey = "audiobookshelf.pending"

    private static func loadPending(from defaults: UserDefaults) -> [String: PendingProgress] {
        guard let data = defaults.data(forKey: pendingKey) else { return [:] }
        return (try? JSONDecoder().decode([String: PendingProgress].self, from: data)) ?? [:]
    }

    private func savePending() {
        defaults.set(try? JSONEncoder().encode(pending), forKey: Self.pendingKey)
    }

    static func uri(of itemId: String) -> String { "abs://audiobook/\(itemId)" }

    var cacheSize: Int64 { cache.size }

    /// Books whose chapters and files are on the device, and the room they take.
    var detailsCount: Int { full.count }
    var detailsSize: Int64 { shelf.size }

    /// Drops the stored chapters and files and fetches them all again.
    func renewDetails() {
        detailsTask?.cancel()
        detailsTask = nil
        detailsProgress = nil
        full = [:]
        renewed = []
        shelf.clear()
        storeDetails()
    }

    func clear() {
        absBooks = []
        absSeries = []
        absContinue = []
        serverShelves = [:]
        serverHidden = []
        serversRefreshed = nil
        hiddenSeries = []
        sessions = []
        listeningStats = nil
        milestones = [:]
        onSessions?()
        detailsTask?.cancel()
        detailsTask = nil
        detailsProgress = nil
        full = [:]
        renewed = []
        refreshed = nil
        loaded = false
        try? FileManager.default.removeItem(at: cache.directory)
        shelf.clear()
    }
}
