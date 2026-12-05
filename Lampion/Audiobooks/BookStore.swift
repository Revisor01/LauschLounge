import Foundation
import Observation
import LampionKit

/// The Audiobookshelf server and its key; the key stays in the keychain.
@MainActor
@Observable
final class AudiobookshelfLink {
    private(set) var server: URL?
    private(set) var isConnected: Bool
    /// The account the key belongs to.
    private(set) var userName: String?

    @ObservationIgnored private let keychain = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.audiobookshelf"))
    private static let serverKey = "audiobookshelf.server"
    private static let userKey = "audiobookshelf.user"

    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        userName = ActiveProfile.defaults.string(forKey: Self.userKey)
        isConnected = stored != nil && KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.audiobookshelf")).value?.isEmpty == false
    }

    var key: String? { keychain.value.flatMap { $0.isEmpty ? nil : $0 } }

    var client: AudiobookshelfClient? {
        guard let server, let key else { return nil }
        return AudiobookshelfClient(base: server, key: key)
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
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), url.host() != nil else {
            return String(localized: "This address does not look right.")
        }
        let name: String
        do {
            name = try await AudiobookshelfClient(base: url, key: cleanKey).userName()
        } catch MAError.invalidCredentials {
            return String(localized: "Audiobookshelf does not accept this key.")
        } catch {
            return error.localizedDescription
        }
        ActiveProfile.defaults.set(url.absoluteString, forKey: Self.serverKey)
        keychain.save(cleanKey)
        server = url
        isConnected = true
        keepUserName(name)
        return nil
    }

    /// Connections from before the name was kept learn it once.
    func loadUserName() async {
        guard isConnected, userName == nil, let client else { return }
        if let name = try? await client.userName() { keepUserName(name) }
    }

    private func keepUserName(_ name: String) {
        userName = name
        ActiveProfile.defaults.set(name, forKey: Self.userKey)
    }

    func remove() {
        keychain.save("")
        ActiveProfile.defaults.removeObject(forKey: Self.serverKey)
        ActiveProfile.defaults.removeObject(forKey: Self.userKey)
        server = nil
        userName = nil
        isConnected = false
    }
}

/// The books, series and listening positions of Audiobookshelf; shown from disk at once, refreshed in the background.
@MainActor
@Observable
final class BookStore {
    private(set) var books: [MediaItem] = []
    private(set) var series: [AudiobookSeries] = []
    private(set) var continueListening: [MediaItem] = []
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
    @ObservationIgnored private var library: String?
    @ObservationIgnored private var refreshed: Date?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Positions heard here and not yet sent, so a dead spot on the road loses nothing.
    @ObservationIgnored private var pending: [String: PendingProgress] = [:]
    @ObservationIgnored private var full: [String: AudiobookshelfClient.Book] = [:]
    @ObservationIgnored private let cache: DiskCache
    // Kept outside the caches folder, so the system does not throw it away when space runs low.
    @ObservationIgnored private let shelf: DiskCache
    @ObservationIgnored private var detailsTask: Task<Void, Never>?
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
    }

    init(link: AudiobookshelfLink) {
        self.link = link
        let base = ActiveProfile.caches
        cache = DiskCache(directory: base.appending(path: "Lampion/Audiobookshelf", directoryHint: .isDirectory))
        let support = ActiveProfile.support
        shelf = DiskCache(directory: support.appending(path: "Lampion/Audiobookshelf", directoryHint: .isDirectory))
        books = cache.load([MediaItem].self, key: "books") ?? []
        series = cache.load([AudiobookSeries].self, key: "series") ?? []
        continueListening = cache.load([MediaItem].self, key: "continue") ?? []
        hiddenSeries = cache.load(Set<String>.self, key: "hiddenSeries") ?? []
        sessions = cache.load([AudiobookshelfClient.Session].self, key: "sessions") ?? []
        listeningStats = cache.load(AudiobookshelfClient.ListeningStats.self, key: "listeningStats")
        milestones = cache.load([String: Milestones].self, key: "milestones") ?? [:]
        states = cache.load([String: PlayState].self, key: "states") ?? [:]
        pending = Self.loadPending()
        loaded = !books.isEmpty
        let shelf = shelf
        // Thousands of books take a moment to read, so it happens off the main thread.
        detailsTask = Task {
            let stored = await Task.detached(priority: .utility) {
                shelf.load([String: AudiobookshelfClient.Book].self, key: "books") ?? [:]
            }.value
            full.merge(stored) { current, _ in current }
        }
    }

    // MARK: Loading

    /// The load belongs to the store, so leaving the screen does not cut it off halfway.
    func load(force: Bool = false) async {
        if let loadTask { return await loadTask.value }
        guard link.client != nil else { return }
        guard force || refreshed.map({ Date.now.timeIntervalSince($0) > freshness }) ?? true else { return }
        let task = Task { await fetch() }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func fetch() async {
        guard let client = link.client else { return }
        loading = true
        defer { loading = false }
        do {
            await deliverProgress()
            let library = try await libraryId(client)
            let progress = try await client.mediaProgress()
            async let allBooks = client.allBooks(library: library, progress: progress)
            async let allSeries = client.allSeries(library: library, progress: progress)
            async let started = client.continueListening()
            async let hidden = client.hiddenSeries()
            async let heard = client.listeningSessions()
            async let stats = client.listeningStats()
            let (books, series, started2) = try await (allBooks, allSeries, (try? started) ?? [])
            if let hidden = try? await hidden { keepHidden(hidden) }
            if let heard = try? await heard, heard != sessions {
                sessions = heard
                cache.save(heard, key: "sessions")
                onSessions?()
            }
            if let stats = try? await stats, stats != listeningStats {
                listeningStats = stats
                cache.save(stats, key: "listeningStats")
            }
            self.books = books
            self.series = series
            continueListening = started2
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
        guard let client = link.client else { return }
        await deliverProgress()
        guard let progress = try? await client.mediaProgress() else { return }
        apply(progress)
        if let started = try? await client.continueListening() {
            continueListening = started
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
        sessions.filter { $0.libraryItemId == book.itemId }.sorted { $0.startedAt > $1.startedAt }
    }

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
        var next: [String: PlayState] = [:]
        for (id, entry) in progress {
            next[Self.uri(of: id)] = PlayState(resumePositionMs: entry.resumePositionMs, fullyPlayed: entry.isFinished)
        }
        for entry in pending.values {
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
        guard let client = link.client, let library = try? await libraryId(client) else { return [] }
        let words = SearchQuery(query)
        async let whole = try? await client.search(library: library, query: query).books
        var books = await whole ?? []
        if let word = words.serverWord, let wider = try? await client.search(library: library, query: word).books {
            let known = Set(books.map(\.uri))
            books += words.filter(wider).filter { !known.contains($0.uri) }
        }
        return books
    }

    /// The book with chapters and files; lists carry only the short form. A stored copy answers at once and is renewed once per launch.
    func book(_ item: MediaItem) async throws -> AudiobookshelfClient.Book {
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
        guard detailsProgress == nil, let client = link.client else { return }
        let previous = detailsTask
        detailsTask = Task {
            await previous?.value
            let missing = books.filter { full[$0.uri] == nil }.map(\.itemId)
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

    // MARK: Playing

    /// The book's files as one stream; a book in several files plays them in a row.
    func source(of item: MediaItem) async throws -> PlaybackSource {
        guard let client = link.client else { throw MAError.authenticationFailed }
        let tracks = AudiobookshelfClient.streamTracks(try await book(item).audioFiles)
        guard !tracks.isEmpty else { throw MediaError.unavailable }
        return PlaybackSource(parts: tracks.map {
            PlaybackSource.Part(url: client.streamURL(itemId: item.itemId, ino: $0.ino), start: $0.startOffset)
        })
    }

    /// What a download needs: the full item and every file with where it begins in the book.
    func downloadParts(of item: MediaItem) async throws -> (MediaItem, [(request: URLRequest, format: String, start: Double)]) {
        guard let client = link.client else { throw MAError.authenticationFailed }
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
        pending[item.itemId] = PendingProgress(itemId: item.itemId, seconds: finished ? duration : Double(seconds), duration: duration, finished: finished)
        states[item.uri] = PlayState(resumePositionMs: finished ? 0 : seconds * 1000, fullyPlayed: finished)
        if finished { dropFromContinueListening(item) }
        savePending()
        Task { await deliverProgress() }
    }

    /// Takes a book out of "Continue Listening" and keeps its position; it comes back once listened to again.
    func hideFromContinueListening(_ item: MediaItem) async {
        guard let client = link.client else { return }
        let before = continueListening
        dropFromContinueListening(item)
        do {
            // A position not yet delivered would bring the book straight back.
            await deliverProgress()
            try await client.hideFromContinueListening(itemId: item.itemId)
            error = nil
        } catch {
            continueListening = before
            cache.save(before, key: "continue")
            self.error = error.localizedDescription
        }
    }

    /// Forgets the position in a book, here and on the server.
    func discardProgress(_ item: MediaItem) async {
        guard let client = link.client else { return }
        let before = (continueListening, states[item.uri], pending[item.itemId])
        pending[item.itemId] = nil
        savePending()
        states[item.uri] = PlayState(resumePositionMs: 0, fullyPlayed: false)
        dropFromContinueListening(item)
        do {
            try await client.discardProgress(itemId: item.itemId)
            error = nil
        } catch {
            continueListening = before.0
            cache.save(before.0, key: "continue")
            states[item.uri] = before.1
            pending[item.itemId] = before.2
            savePending()
            self.error = error.localizedDescription
        }
    }

    private func dropFromContinueListening(_ item: MediaItem) {
        guard continueListening.contains(where: { $0.uri == item.uri }) else { return }
        continueListening.removeAll { $0.uri == item.uri }
        cache.save(continueListening, key: "continue")
    }

    func deliverProgress() async {
        guard let client = link.client else { return }
        for entry in pending.values {
            do {
                try await client.updateProgress(itemId: entry.itemId, currentTime: entry.seconds, duration: entry.duration, isFinished: entry.finished)
                if pending[entry.itemId]?.seconds == entry.seconds { pending[entry.itemId] = nil }
            } catch {
                continue
            }
        }
        savePending()
    }

    private static let pendingKey = "audiobookshelf.pending"

    private static func loadPending() -> [String: PendingProgress] {
        guard let data = ActiveProfile.defaults.data(forKey: pendingKey) else { return [:] }
        return (try? JSONDecoder().decode([String: PendingProgress].self, from: data)) ?? [:]
    }

    private func savePending() {
        ActiveProfile.defaults.set(try? JSONEncoder().encode(pending), forKey: Self.pendingKey)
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
        books = []
        series = []
        continueListening = []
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
