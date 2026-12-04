import SwiftUI
import WidgetKit
import LampionKit

/// App state: the account, the live connection, players and queues, and the chosen player.
@MainActor
@Observable
final class AppModel {
    enum ConnectionState: Equatable {
        case signedOut
        case connecting
        case connected
        case failed(String)
        case needsSignIn
    }

    private(set) var account: Account?
    private(set) var state: ConnectionState = .signedOut
    private(set) var serverInfo: ServerInfo?
    private(set) var players: [String: Player] = [:]
    private(set) var queues: [String: PlayerQueue] = [:]
    private(set) var client: MAClient?
    var errorMessage: String?
    var showsNowPlaying = false
    /// Library pages survive tab switches and reconnects.
    @ObservationIgnored private var pagers: [LibrarySection: LibraryPager] = [:]

    var selectedPlayerId: String? {
        didSet {
            store.selectedPlayerId = selectedPlayerId
            publishSnapshot()
        }
    }

    private var connection: MAConnection?
    private var listenTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    @ObservationIgnored private var connectAttempt = 0
    private var isActive = true
    private let store = AccountStore()
    private var lastSnapshot: NowPlayingSnapshot?
    private var widgetArtwork: (url: URL, data: Data)?

    init() {
        account = store.account
        selectedPlayerId = store.selectedPlayerId
        state = account == nil ? .signedOut : .connecting
        restoreShelves()
        outbox = ProgressOutbox.load(from: outboxFile)
        offline.onProgress = { [weak self] item, seconds, finished in self?.heardOffline(item, seconds: seconds, finished: finished) }
        offline.onChange = { [weak self] in self?.syncLocalState() }
        offline.fileOf = { [downloads] record in
            // A followed episode that is not downloaded streams from its publisher.
            if record.fileName.isEmpty, let remote = record.item.downloadURL { return remote }
            return downloads.fileURL(of: record)
        }
        offline.resumeOf = { [weak self] record in self?.resumePoint(of: record.item) ?? 0 }
        Task { [feeds] in await feeds.load() }
    }

    /// Lists stored on this device for the signed-in server, so screens fill before the server answers.
    @ObservationIgnored private(set) var diskCache: DiskCache?

    /// Audiobook series and the podcast feed.
    let spoken = SpokenWordStore()

    /// Podcasts this iPhone follows itself, without the server.
    let feeds = LocalPodcastStore()

    private func restoreShelves() {
        diskCache = account.map { DiskCache.forServer($0.address) }
        spoken.restore(from: diskCache)
        audiobooks = diskCache?.load([MediaItem].self, key: "audiobooks") ?? []
        continueListening = diskCache?.load([MediaItem].self, key: "continue") ?? []
        audiobooksLoaded = false
        audiobooksServer = nil
        music.restore(from: diskCache)
    }

    /// Drops the lists and covers kept on this device; the next visit loads them from the server.
    func clearCaches() async {
        clearLists()
        await ArtworkLoader.shared.clear()
    }

    /// Drops the stored lists; screens load them from the server on the next visit.
    func clearLists() {
        diskCache?.clear()
        restoreShelves()
    }

    /// Bytes the stored lists of this server take up.
    var listsSize: Int64 { diskCache?.size ?? 0 }

    /// Writes off the main thread; the shelf can be several megabytes.
    private func cacheInBackground<T: Encodable & Sendable>(_ value: T, key: String) {
        guard let diskCache else { return }
        Task.detached(priority: .utility) { diskCache.save(value, key: key) }
    }

    // MARK: Derived state

    /// The address the connection runs over: at home the home address, away the second one.
    var address: ServerAddress? { activeAddress ?? account?.address }

    private(set) var activeAddress: ServerAddress?

    /// True while connected over the address for away from home.
    var isAway: Bool { account.map { activeAddress != nil && activeAddress != $0.address } ?? false }

    /// Saves the address for away; an empty text removes it. False when the text is no address.
    func setRemoteAddress(_ text: String) -> Bool {
        guard let account else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let remote = trimmed.isEmpty ? nil : ServerAddress(userInput: trimmed)
        guard trimmed.isEmpty || remote != nil else { return false }
        let updated = account.with(remoteAddress: remote)
        guard updated != account else { return true }
        do { try store.update(updated) } catch { errorMessage = error.localizedDescription; return false }
        self.account = updated
        Task { await connect() }
        return true
    }

    var token: String? { store.token() }

    /// The account token for a URL on this server only; covers from elsewhere load without it.
    func token(for url: URL) -> String? {
        address?.owns(url) == true ? token : nil
    }

    /// Where a cover loads from: the server's image proxy, or the publisher for podcasts this iPhone follows.
    func imageURL(for image: MediaImage, size: Int = 0) -> URL? {
        if image.provider == LocalFeed.provider { return URL(string: image.path) }
        return address?.imageURL(for: image, size: size)
    }

    /// Players to offer in the picker, playing ones first.
    var selectablePlayers: [Player] {
        players.values.filter(\.isSelectable).sorted {
            if ($0.playbackState == .playing) != ($1.playbackState == .playing) { return $0.playbackState == .playing }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var selectedPlayer: Player? {
        if let id = selectedPlayerId, let player = players[id] { return player }
        return nil
    }

    var currentQueue: PlayerQueue? {
        guard let player = selectedPlayer else { return nil }
        return queues[player.queueId] ?? queues[player.playerId]
    }

    /// What the chosen player plays, from its queue or, for outside sources, from the player.
    var nowPlaying: NowPlaying? {
        if offlineInFront, let record = offline.record {
            return NowPlaying(
                title: record.item.name, subtitle: offlineSubtitle(record),
                artwork: (record.item.thumb ?? record.podcast?.thumb).flatMap { imageURL(for: $0, size: 600) },
                duration: offline.duration, mediaType: record.item.mediaType
            )
        }
        guard let player = selectedPlayer else { return nil }
        let queue = currentQueue
        if let item = queue?.currentItem {
            return NowPlaying(
                title: item.title, subtitle: item.subtitle,
                artwork: item.artwork.flatMap { imageURL(for: $0, size: 600) },
                duration: item.duration ?? item.mediaItem?.duration, mediaType: item.mediaItem?.mediaType ?? .track
            )
        }
        if let media = player.currentMedia, let title = media.title {
            return NowPlaying(
                title: title, subtitle: media.artist ?? "", artwork: address?.resolve(imageURLString: media.imageUrl),
                duration: media.duration, mediaType: media.mediaType
            )
        }
        return nil
    }

    var isPlaying: Bool {
        if offlineInFront { return offline.isPlaying }
        return (currentQueue?.state ?? selectedPlayer?.playbackState) == .playing
    }

    // MARK: Account

    func signIn(account: Account, token: String) throws {
        try store.save(account, token: token)
        self.account = account
        state = .connecting
        restoreShelves()
        Task { await connect() }
    }

    func signOut() {
        reconnectTask?.cancel()
        listenTask?.cancel()
        let connection = connection
        Task { await connection?.disconnect() }
        self.connection = nil
        client = nil
        store.signOut()
        activeAddress = nil
        stopLocalPlayback()
        offline.stop()
        diskCache?.clear()
        account = nil
        restoreShelves()
        players = [:]
        queues = [:]
        pagers = [:]
        serverInfo = nil
        lastSnapshot = nil
        state = .signedOut
        WidgetCenter.shared.reloadAllTimelines()
    }

    func pager(for section: LibrarySection) -> LibraryPager {
        if let pager = pagers[section] { return pager }
        let pager = LibraryPager(section: section)
        pagers[section] = pager
        return pager
    }

    // MARK: Connection

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isActive = true
            if account != nil, state != .connected, state != .needsSignIn { Task { await connect() } }
        case .background:
            if holdsConnectionInBackground { return }
            isActive = false
            reconnectTask?.cancel()
            listenTask?.cancel()
            let connection = connection
            Task { await connection?.disconnect() }
            self.connection = nil
            if state == .connected { state = .connecting }
        default:
            break
        }
    }

    func connect() async {
        guard let account else { state = .signedOut; return }
        guard let token = store.token() else { state = .needsSignIn; return }
        reconnectTask?.cancel()
        listenTask?.cancel()
        if let old = connection { await old.disconnect() }
        state = .connecting
        connectAttempt += 1
        let attempt = connectAttempt
        let reachable = await ServerAddress.firstReachable(account.addresses) ?? account.address
        // A newer attempt started while this one looked for the server.
        guard attempt == connectAttempt, self.account == account else { return }
        let connection = MAConnection(address: reachable, token: token)
        self.connection = connection
        do {
            serverInfo = try await connection.connect()
            let client = MAClient(sender: connection)
            async let loadedPlayers = client.players()
            async let loadedQueues = client.queues()
            let (players, queues) = try await (loadedPlayers, loadedQueues)
            guard self.connection === connection else { return }
            self.client = client
            if activeAddress != reachable { activeAddress = reachable }
            store.activeAddress = reachable
            self.players = Dictionary(players.map { ($0.playerId, $0) }, uniquingKeysWith: { _, last in last })
            self.queues = Dictionary(queues.map { ($0.queueId, $0) }, uniquingKeysWith: { _, last in last })
            state = .connected
            reconnectAttempt = 0
            startLocalPlayback()
            if selectedPlayer == nil { selectedPlayerId = preferredPlayerId() }
            publishSnapshot()
            listen(to: connection)
            deliverProgress()
        } catch MAError.authenticationFailed {
            state = .needsSignIn
        } catch {
            guard self.connection === connection else { return }
            state = .failed(error.localizedDescription)
            scheduleReconnect()
        }
    }

    private func listen(to connection: MAConnection) {
        listenTask = Task { [weak self] in
            for await event in connection.events {
                self?.apply(event)
            }
            guard let self, !Task.isCancelled, self.connection === connection else { return }
            self.client = nil
            self.state = .failed(String(localized: "Connection lost"))
            self.scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard isActive, account != nil else { return }
        let delays: [Double] = [1, 2, 5, 10, 30]
        let delay = delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.connect()
        }
    }

    private func apply(_ event: MAEvent) {
        switch event.name {
        case "player_added", "player_updated":
            if let player = try? event.data.decode(Player.self) { players[player.playerId] = player }
        case "player_removed":
            if let id = event.objectId { players[id] = nil }
        case "queue_added", "queue_updated":
            if let queue = try? event.data.decode(PlayerQueue.self) { queues[queue.queueId] = queue }
        case "queue_time_updated":
            if let id = event.objectId, let queue = queues[id], case .number(let seconds) = event.data {
                queues[id] = queue.withElapsedTime(seconds)
            }
            return
        case "playlog_updated":
            applyPlaylog(event)
            return
        default:
            return
        }
        if selectedPlayer == nil, let id = preferredPlayerId() { selectedPlayerId = id }
        publishSnapshot()
    }

    private func preferredPlayerId() -> String? {
        let candidates = selectablePlayers.filter(\.available)
        return (candidates.first { $0.playbackState == .playing } ?? candidates.first)?.playerId
    }

    // MARK: Commands

    /// Runs a command and shows its error, if any.
    func perform(_ operation: @escaping (MAClient) async throws -> Void) {
        guard let client else {
            errorMessage = MAError.notConnected.localizedDescription
            return
        }
        Task {
            do {
                try await operation(client)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// True while the server resolves a start request, which can take a minute for streaming sources.
    private(set) var isStartingPlayback = false

    /// Runs a start request once and ignores further taps until the server answers.
    func performStart(_ operation: @escaping (MAClient) async throws -> Void) {
        guard !isStartingPlayback else { return }
        guard let client else {
            errorMessage = MAError.notConnected.localizedDescription
            return
        }
        isStartingPlayback = true
        Task {
            defer { isStartingPlayback = false }
            do {
                try await operation(client)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func play(_ item: MediaItem, option: QueueOption = .play) {
        if item.isFromFeed { return playOnPhone([item], option: option) }
        if option == .play || option == .replace, playOffline(item) { return }
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        if selectedPlayerId == localPlayerId { offline.stop() }
        if option == .play || option == .replace {
            performStart { try await $0.play(item, queueId: queueId, option: option) }
        } else {
            perform { try await $0.play(item, queueId: queueId, option: option) }
        }
    }

    func play(_ items: [MediaItem], startingAt item: MediaItem? = nil, option: QueueOption = .replace) {
        if let first = items.first, first.isFromFeed {
            let start = item.flatMap { wanted in items.firstIndex { $0.uri == wanted.uri } } ?? 0
            return playOnPhone(Array(items[start...]), option: option)
        }
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        if selectedPlayerId == localPlayerId, option == .play || option == .replace { offline.stop() }
        let uris = items.map(\.uri)
        if option == .play || option == .replace {
            performStart { try await $0.play(uris: uris, queueId: queueId, option: option, startItem: item?.uri) }
        } else {
            perform { try await $0.play(uris: uris, queueId: queueId, option: option, startItem: item?.uri) }
        }
    }

    func transport(_ command: MAClient.QueueCommand) {
        if offlineInFront {
            switch command {
            case .play: offline.resume()
            case .pause: offline.pause()
            case .playPause: offline.toggle()
            case .stop: offline.stop()
            case .next: offline.next()
            case .previous: offline.previous()
            }
            return
        }
        guard let queueId = selectedPlayer?.queueId else { return }
        perform { try await $0.queue(command, queueId: queueId) }
    }

    func seek(to seconds: Double) {
        if offlineInFront { return offline.seek(to: seconds) }
        guard let queueId = selectedPlayer?.queueId else { return }
        if let queue = queues[queueId] { queues[queueId] = queue.withElapsedTime(seconds) }
        perform { try await $0.seek(queueId: queueId, to: seconds) }
    }

    func skip(seconds: Int) {
        if offlineInFront { return offline.skip(seconds) }
        guard let queueId = selectedPlayer?.queueId else { return }
        perform { try await $0.skip(queueId: queueId, seconds: seconds) }
    }

    func setVolume(_ level: Int, for playerId: String) {
        if playerId == localPlayerId { return localPlayback.setVolume(level) }
        perform { try await $0.setVolume(playerId: playerId, level: level) }
    }

    /// The volume to show; this device shows its own, which the side buttons change without the server.
    func volumeLevel(of player: Player) -> Int? {
        player.playerId == localPlayerId ? localPlayback.systemVolume.level : player.volumeLevel
    }

    func toggleShuffle() {
        guard let queue = currentQueue else { return }
        let enabled = !queue.shuffleEnabled
        perform { try await $0.setShuffle(queueId: queue.queueId, enabled: enabled) }
    }

    func cycleRepeat() {
        guard let queue = currentQueue else { return }
        let next: RepeatMode = switch queue.repeatMode {
        case .off: .all
        case .all: .one
        default: .off
        }
        perform { try await $0.setRepeat(queueId: queue.queueId, mode: next) }
    }

    /// Sets the volume of the chosen player, or of its whole group when others play along.
    func setPlayingVolume(_ level: Int) {
        guard let player = selectedPlayer else { return }
        guard !player.followers.isEmpty else { return setVolume(level, for: player.playerId) }
        perform { try await $0.setGroupVolume(playerId: player.playerId, level: level) }
    }

    // MARK: Groups

    /// Speakers that can play along with the chosen one.
    /// Speakers that can join the chosen one; this device counts too, though the server hides it from its own lists.
    var groupCandidates: [Player] {
        guard let leader = selectedPlayer else { return [] }
        return leader.canGroupWith.compactMap { players[$0] }
            .filter { $0.enabled && (!$0.hidden || $0.playerId == localPlayerId) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The chosen speaker followed by everything that could play with it.
    var groupPlayers: [Player] {
        guard let leader = selectedPlayer else { return [] }
        return [leader] + groupCandidates.filter { $0.playerId != leader.playerId }
    }

    /// Whether a speaker plays in the chosen group, as its leader or as a member.
    func playsAlong(_ player: Player) -> Bool {
        guard let leader = selectedPlayer else { return false }
        return player.playerId == leader.playerId || leader.followers.contains(player.playerId)
    }

    /// Adds a speaker to the group or takes it out; taking out the leader hands the music to a remaining member.
    func setPlaysAlong(_ player: Player, _ along: Bool) {
        let wanted = groupPlayers.filter { $0.playerId == player.playerId ? along : playsAlong($0) }
        changeGroup(to: wanted.map(\.playerId))
    }

    /// Every available speaker plays along, or only the leader.
    func setAllPlayAlong(_ along: Bool) {
        guard let leader = selectedPlayer else { return }
        let wanted = along ? groupPlayers.filter { $0.available || playsAlong($0) } : [leader]
        changeGroup(to: wanted.map(\.playerId))
    }

    private func changeGroup(to wanted: [String]) {
        guard let leader = selectedPlayer,
              let plan = GroupPlan.change(leader: leader.playerId, followers: leader.followers, to: wanted, queueOf: { [players] in players[$0]?.queueId ?? $0 }),
              !plan.steps.isEmpty else { return }
        if plan.leader != leader.playerId {
            if leader.playerId == localPlayerId, offline.isPlaying { offline.pause() }
            localStore.prefersLocal = plan.leader == localPlayerId
            selectedPlayerId = plan.leader
        }
        perform { try await $0.apply(plan) }
    }

    /// Moves what plays on the chosen player to another one and follows it.
    func transfer(to target: Player) {
        guard let source = selectedPlayer, source.playerId != target.playerId else { return }
        let sourceQueue = source.queueId
        selectedPlayerId = target.playerId
        perform { try await $0.transfer(from: sourceQueue, to: target.queueId) }
    }

    // MARK: Local playback

    @ObservationIgnored private lazy var localPlayback = LocalPlayback(model: self)
    @ObservationIgnored private let localStore = LocalPlayerStore()
    @ObservationIgnored private var tracksLocalState = false

    /// The id this device is registered under as a player, once it has one.
    var localPlayerId: String? { localStore.playerId }

    /// This device as a player, while the server lists it.
    var localPlayer: Player? { localPlayerId.flatMap { players[$0] } }

    var localPlaybackStatus: LocalPlayback.Status { localPlayback.status }

    var isLocalPlaying: Bool {
        guard let player = localPlayer else { return false }
        return (queues[player.queueId]?.state ?? player.playbackState) == .playing
    }

    /// Playing here keeps the app awake, so the connections must outlive the move to the background.
    var holdsConnectionInBackground: Bool { localPlayback.isStreaming || isLocalPlaying }

    /// Takes the person's choice of speaker, optionally moving what plays along.
    func choosePlayer(_ player: Player, moving: Bool = false) {
        // A downloaded episode plays only on this iPhone; another speaker gets the server's stream.
        if player.playerId != localPlayerId {
            if offline.isPlaying { offline.pause() }
            phoneInFront = false
        }
        localStore.prefersLocal = player.playerId == localPlayerId
        if moving { transfer(to: player) } else { selectedPlayerId = player.playerId }
    }

    /// Registers this device as a player; on first launch it also becomes the chosen one.
    private func startLocalPlayback() {
        guard let address, let token else { return }
        if localStore.prefersLocal == nil { localStore.prefersLocal = selectedPlayerId == nil }
        localPlayback.start(url: address.sendspinURL, token: token)
        if !tracksLocalState {
            tracksLocalState = true
            trackLocalState()
        }
    }

    private func stopLocalPlayback() {
        localPlayback.stop()
        localStore.prefersLocal = nil
    }

    /// Follows players and queues, since this device's player comes and goes with its connection.
    private func trackLocalState() {
        withObservationTracking {
            syncLocalState()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackLocalState() }
        }
    }

    private func syncLocalState() {
        if let record = offline.record {
            localPlayback.lockScreen.update(
                NowPlayingCenter.State(
                    title: record.item.name, subtitle: offlineSubtitle(record),
                    artwork: (record.item.thumb ?? record.podcast?.thumb).flatMap { imageURL(for: $0, size: 600) },
                    duration: offline.duration, elapsed: offline.position, isPlaying: offline.isPlaying, isSpokenWord: !offline.isMusic
                ),
                token: { [weak self] in self?.token(for: $0) }
            )
            return
        }
        guard account != nil, let player = localPlayer else {
            localPlayback.lockScreen.markPaused()
            return
        }
        if localStore.prefersLocal == true, selectedPlayerId != player.playerId { selectedPlayerId = player.playerId }
        let queue = queues[player.queueId] ?? queues[player.playerId]
        guard let item = queue?.currentItem else {
            localPlayback.lockScreen.update(nil, token: { _ in nil })
            return
        }
        let mediaType = item.mediaItem?.mediaType ?? .track
        localPlayback.lockScreen.update(
            NowPlayingCenter.State(
                title: item.title, subtitle: item.subtitle,
                artwork: item.artwork.flatMap { imageURL(for: $0, size: 600) },
                duration: item.duration ?? item.mediaItem?.duration, elapsed: queue?.position() ?? 0,
                isPlaying: queue?.state == .playing,
                isSpokenWord: mediaType == .audiobook || mediaType == .podcastEpisode
            ),
            token: { [weak self] in self?.token(for: $0) }
        )
    }

    /// Sends a transport command for this device's queue.
    func localTransport(_ command: MAClient.QueueCommand) {
        guard let queueId = localQueueId else { return }
        Task { try? await sendLocal { try await $0.queue(command, queueId: queueId) } }
    }

    /// Runs a lock screen button; the app may have slept, so both connections are brought back first.
    func localRemote(_ command: NowPlayingCenter.Command) {
        if offline.isActive {
            switch command {
            case .play: offline.resume()
            case .pause: offline.pause()
            case .toggle: offline.toggle()
            case .skip(let seconds): offline.skip(seconds)
            case .seek(let position): offline.seek(to: position)
            case .next: offline.next()
            case .previous: offline.previous()
            }
            return
        }
        guard let queueId = localQueueId else { return }
        let playing = isLocalPlaying
        Task {
            var starts = false
            switch command {
            case .play: starts = true
            case .toggle: starts = !playing
            default: break
            }
            if starts {
                localPlayback.prepareForPlayback()
                if connection == nil { await connect() }
                _ = await localPlayback.waitUntilReady()
            }
            try? await sendLocal { client in
                switch command {
                case .play: try await client.queue(.play, queueId: queueId)
                case .pause: try await client.queue(.pause, queueId: queueId)
                case .toggle: try await client.queue(playing ? .pause : .play, queueId: queueId)
                case .next: try await client.queue(.next, queueId: queueId)
                case .previous: try await client.queue(.previous, queueId: queueId)
                case .skip(let seconds): try await client.skip(queueId: queueId, seconds: seconds)
                case .seek(let position): try await client.seek(queueId: queueId, to: position)
                }
            }
        }
    }

    func pairLocalPlayer(_ token: SendspinPairingToken) {
        Task { try? await client?.pairAppPlayer(token: token) }
    }

    private var localQueueId: String? { localPlayer?.queueId ?? localPlayerId }

    /// Tries the live connection first; after a sleep it can be dead, then the request goes over HTTP.
    private func sendLocal(_ operation: @Sendable (MAClient) async throws -> Void) async throws {
        if let client, connection != nil {
            do {
                return try await operation(client)
            } catch MAError.server(let code, let details) {
                throw MAError.server(code: code, details: details)
            } catch {}
        }
        guard let http = store.httpClient() else { throw MAError.notConnected }
        try await operation(MAClient(sender: http))
    }

    // MARK: Spoken word

    /// The full current audiobook or episode; queue items can lack chapters.
    private(set) var spokenItem: MediaItem?
    /// Play states changed during this session, by URI; newer than what loaded lists carry.
    private(set) var playStates: [String: PlayState] = [:]
    private(set) var sleepGoal: SleepTimerGoal?
    private(set) var audiobooks: [MediaItem] = []
    private(set) var continueListening: [MediaItem] = []
    private(set) var audiobooksLoaded = false
    private(set) var audiobooksError: String?
    /// Set while the shelf loads; how many pages have arrived.
    private(set) var audiobooksProgress: SyncProgress?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var audiobooksServer: String?

    static let speedChoices: [Double] = [0.8, 1, 1.2, 1.5, 1.75, 2]

    /// The audiobook or episode in the chosen player's queue, as the queue carries it.
    var currentSpokenMedia: MediaItem? {
        guard let media = currentQueue?.currentItem?.mediaItem,
              media.mediaType == .audiobook || media.mediaType == .podcastEpisode else { return nil }
        return media
    }

    var currentChapters: [Chapter] {
        guard let media = currentSpokenMedia else { return [] }
        if let full = spokenItem, full.isSame(as: media), !full.details.chapters.isEmpty { return full.details.chapters }
        return media.details.chapters
    }

    func currentChapter(at date: Date = .now) -> Chapter? {
        currentChapters.current(at: currentQueue?.position(at: date) ?? 0)
    }

    func isCurrent(_ item: MediaItem) -> Bool {
        if offlineInFront { return offline.record?.item.isSame(as: item) ?? false }
        return currentSpokenMedia.map { $0.isSame(as: item) } ?? false
    }

    /// Where the item in front plays now, offline or in the chosen queue.
    private func livePosition() -> Double? {
        offlineInFront ? offline.position : currentQueue?.position()
    }

    /// Fetches the full item behind the current queue item once per item.
    func loadSpokenItem() async {
        guard let media = currentSpokenMedia, let client else { return }
        if let spokenItem, spokenItem.isSame(as: media) { return }
        if let full = try? await client.item(uri: media.uri), currentSpokenMedia?.uri == media.uri { spokenItem = full }
    }

    func playState(for item: MediaItem) -> PlayState {
        storedState(of: item) ?? item.playState
    }

    /// The newest known state: this iPhone's for followed feeds, the session's for server items.
    private func storedState(of item: MediaItem) -> PlayState? {
        item.isFromFeed ? feeds.state(of: item.uri) : playStates[item.uri]
    }

    /// Play states for episode lists, followed feeds included.
    var episodeStates: [String: PlayState] {
        feeds.isEmpty ? playStates : playStates.merging(feeds.states.states) { _, local in local }
    }

    /// Listening state of an item; the item that plays right now follows the live position.
    func listeningState(of item: MediaItem) -> ListeningState {
        if isCurrent(item), let duration = item.duration, duration > 0, let position = livePosition(), position > 0 {
            return .inProgress(min(position / duration, 1))
        }
        return item.listeningState(storedState(of: item))
    }

    /// Seconds left to hear, live for the item that plays right now.
    func remainingSeconds(of item: MediaItem) -> Double? {
        if isCurrent(item), let duration = item.duration, duration > 0, let position = livePosition() {
            return max(0, duration - position)
        }
        return item.remainingSeconds(storedState(of: item))
    }

    func setPlayed(_ played: Bool, for item: MediaItem) {
        if item.isFromFeed { return feeds.setState(PlayState(resumePositionMs: 0, fullyPlayed: played), for: item.uri) }
        let before = playStates[item.uri]
        playStates[item.uri] = PlayState(resumePositionMs: 0, fullyPlayed: played)
        guard let client else {
            playStates[item.uri] = before
            errorMessage = MAError.notConnected.localizedDescription
            return
        }
        Task {
            do {
                if played { try await client.markPlayed(item) } else { try await client.markUnplayed(item) }
                if let fresh = try? await client.continueListening() { continueListening = fresh.filter { $0.mediaType == .audiobook } }
            } catch {
                playStates[item.uri] = before
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Takes a `playlog_updated` event, so lists follow playback on any device.
    func applyPlaylog(_ event: MAEvent) {
        guard let update = try? event.data.decode(PlaylogUpdate.self) else { return }
        playStates[update.uri] = update.playState
    }

    /// Drops session overrides for items that were just loaded fresh.
    func forgetPlayStates(for items: [MediaItem]) {
        for item in items { playStates[item.uri] = nil }
    }

    /// Reloads the started books; cheap enough for every visit to the shelf.
    func refreshContinueListening() async {
        guard let client, let fresh = try? await client.continueListening() else { return }
        continueListening = fresh.filter { $0.mediaType == .audiobook }
        forgetPlayStates(for: continueListening)
        cacheInBackground(continueListening, key: "continue")
    }

    /// Fetches the shelf when it is missing or forced; a stored shelf stays on screen meanwhile.
    func loadAudiobooks(force: Bool = false) async {
        guard let client else { return }
        // A shelf loaded from another server must not survive a change of account.
        let server = serverInfo?.serverId
        if let known = audiobooksServer, known != server {
            audiobooks = []
            continueListening = []
            playStates = [:]
            audiobooksLoaded = false
        }
        audiobooksServer = server
        async let continuing: Void = refreshContinueListening()
        guard force || !audiobooksLoaded else {
            await continuing
            return
        }
        defer { audiobooksProgress = nil }
        do {
            let all = try await client.allAudiobooks { [weak self] step in
                await self?.showAudiobooksProgress(step)
            }
            audiobooks = all
            audiobooksLoaded = true
            audiobooksError = nil
            forgetPlayStates(for: all)
            cacheInBackground(all, key: "audiobooks")
        } catch {
            audiobooksError = error.localizedDescription
        }
        await continuing
    }

    private func showAudiobooksProgress(_ step: SyncProgress) {
        audiobooksProgress = step
    }

    /// Jumps to a chapter; an item that is not playing yet starts first.
    func playChapter(_ chapter: Chapter, of item: MediaItem) {
        if isCurrent(item) {
            seek(to: chapter.start)
            if !isPlaying { transport(.play) }
            return
        }
        if item.isFromFeed { return playOnPhone([item], from: chapter.start) }
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        guard let client else { errorMessage = MAError.notConnected.localizedDescription; return }
        Task {
            do {
                try await client.play(item, queueId: queueId)
                // The server only accepts a seek once the item is the current one.
                for _ in 0..<40 where !(isCurrent(item) && isPlaying) {
                    try await Task.sleep(for: .milliseconds(250))
                }
                guard isCurrent(item) else { return }
                try await client.seek(queueId: queueId, to: chapter.start)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    var playbackSpeed: Double { offlineInFront ? offline.speed : currentQueue?.playbackSpeed ?? 1 }

    func setPlaybackSpeed(_ speed: Double) {
        if offlineInFront { return offline.setSpeed(speed) }
        guard let queueId = selectedPlayer?.queueId else { return }
        perform { try await $0.setPlaybackSpeed(queueId: queueId, speed: speed) }
    }

    /// When the chosen player's sleep timer stops playback, as the server reports it.
    var sleepTimerEnd: Date? {
        guard let expiry = selectedPlayer?.sleepTimerExpiresAt else { return nil }
        let date = Date(timeIntervalSince1970: expiry)
        return date > .now ? date : nil
    }

    /// Sets or clears the sleep timer; the server keeps the time, so it also fires while the app is closed.
    func setSleepTimer(_ goal: SleepTimerGoal?) {
        sleepTask?.cancel()
        sleepGoal = goal
        guard let playerId = selectedPlayer?.playerId else { return }
        guard let goal else {
            perform { try await $0.clearSleepTimer(playerId: playerId) }
            return
        }
        sleepTask = Task { [weak self] in
            var armed: Double?
            while !Task.isCancelled {
                guard let self, self.sleepGoal == goal, self.selectedPlayerId == playerId else { return }
                let seconds = goal.seconds(
                    position: self.currentQueue?.position() ?? 0, duration: self.nowPlaying?.duration,
                    chapters: self.currentChapters, speed: self.playbackSpeed
                )
                if let seconds, let client = self.client {
                    let wanted = Date.now.timeIntervalSince1970 + Double(seconds)
                    // Seeking, pausing and speed changes move the end of a chapter; the timer follows.
                    if armed.map({ abs($0 - wanted) > 3 }) ?? true {
                        do {
                            armed = try await client.setSleepTimer(playerId: playerId, seconds: seconds) ?? wanted
                        } catch {
                            self.errorMessage = error.localizedDescription
                            self.sleepGoal = nil
                            return
                        }
                    }
                } else if armed == nil {
                    self.sleepGoal = nil
                    return
                }
                if case .minutes = goal { return }
                try? await Task.sleep(for: .seconds(5))
                if let armed, armed <= Date.now.timeIntervalSince1970 {
                    self.sleepGoal = nil
                    return
                }
            }
        }
    }

    // MARK: Downloads

    let downloads = DownloadManager()
    let offline = OfflinePlayer()
    @ObservationIgnored private var outbox = ProgressOutbox()
    @ObservationIgnored private var delivering = false
    private var outboxFile: URL { downloads.folder.appending(path: "progress.json") }

    /// Offline playback is what the app shows while this iPhone is the speaker or the server is out of reach.
    var offlineInFront: Bool {
        offline.isActive && (phoneInFront || selectedPlayerId == nil || selectedPlayerId == localPlayerId || client == nil)
    }

    /// Set when something starts on this iPhone itself, so it stays in front until another speaker is chosen.
    private(set) var phoneInFront = false

    /// Plays a downloaded item from its file when this iPhone is the speaker or there is no server; false otherwise.
    // MARK: Audiobookshelf

    @ObservationIgnored private let audiobookshelfKeys = KeychainItem(service: "de.godsapp.lampion.audiobookshelf")
    private(set) var hasAudiobookshelfKey = KeychainItem(service: "de.godsapp.lampion.audiobookshelf").value?.isEmpty == false
    private static let audiobookshelfServerKey = "audiobookshelf.server"

    /// The address the person entered, otherwise the one the book covers point to.
    var audiobookshelfServer: URL? {
        if let saved = UserDefaults.standard.string(forKey: Self.audiobookshelfServerKey), let url = URL(string: saved) { return url }
        return audiobooks.lazy.compactMap(\.audiobookshelfServer).first
    }

    private var audiobookshelf: AudiobookshelfClient? {
        guard let server = audiobookshelfServer, let key = audiobookshelfKeys.value, !key.isEmpty else { return nil }
        return AudiobookshelfClient(base: server, key: key)
    }

    /// Checks address and key against the server and keeps them only when they work; returns what went wrong.
    func saveAudiobookshelf(server: String, key: String) async -> String? {
        let trimmed = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true, url.host() != nil else {
            return String(localized: "The address is not valid.")
        }
        do {
            try await AudiobookshelfClient(base: url, key: key.trimmingCharacters(in: .whitespacesAndNewlines)).verify()
        } catch MAError.invalidCredentials {
            return String(localized: "Audiobookshelf does not accept this key.")
        } catch {
            return error.localizedDescription
        }
        UserDefaults.standard.set(trimmed, forKey: Self.audiobookshelfServerKey)
        audiobookshelfKeys.save(key)
        hasAudiobookshelfKey = true
        return nil
    }

    func removeAudiobookshelfKey() {
        audiobookshelfKeys.save("")
        UserDefaults.standard.removeObject(forKey: Self.audiobookshelfServerKey)
        hasAudiobookshelfKey = false
    }

    /// Whether an item can go onto the device: episodes from their publisher, books with an Audiobookshelf key.
    func canDownload(_ item: MediaItem) -> Bool {
        if downloads.canDownload(item) { return true }
        if item.plexRatingKey != nil { return plex.isSignedIn }
        return item.audiobookshelfId != nil && hasAudiobookshelfKey
    }

    /// A book needs its file looked up first; the full item comes along for its chapters.
    func download(_ item: MediaItem, podcast: MediaItem?) {
        if item.plexRatingKey != nil { return downloadFromPlex([item], collection: podcast) }
        guard item.mediaType == .audiobook, let id = item.audiobookshelfId else {
            downloads.download(item, podcast: podcast)
            return
        }
        guard let abs = audiobookshelf else {
            downloads.fail(item, String(localized: "Add your Audiobookshelf key in Settings to download books."))
            return
        }
        downloads.prepare(item)
        let client = client
        Task {
            do {
                let files = try await abs.audioFiles(of: id)
                guard let file = files.first else { throw MAError.unexpectedResponse }
                guard files.count == 1 else {
                    downloads.fail(item, String(localized: "This book consists of several files; Lampion can only download books in one file so far."))
                    return
                }
                guard downloads.isDownloading(item) else { return }
                let full = (try? await client?.item(uri: item.uri)) ?? item
                downloads.cancel(item)
                downloads.download(full, podcast: nil, request: abs.downloadRequest(itemId: id, file: file), format: file.ext)
            } catch {
                downloads.fail(item, error.localizedDescription)
            }
        }
    }

    // MARK: Plex

    let plex = PlexLink()

    /// Signs in to Plex and picks the server the music server reads from, so both use the same library.
    func startPlexSignIn() {
        let client = client
        Task {
            var preferred: String?
            if let client, let source = try? await client.providers().first(where: { $0.domain == "plex" }) {
                preferred = try? await client.library(.tracks, providers: [source.instanceId], limit: 1).first?.plexServerId
            }
            plex.startSignIn(preferredServer: preferred)
        }
    }

    /// Tracks still missing on this iPhone, of those that can come from Plex.
    func tracksToDownload(_ tracks: [MediaItem]) -> [MediaItem] {
        tracks.filter { $0.plexRatingKey != nil && downloads.record(for: $0) == nil && !downloads.isDownloading($0) }
    }

    /// How many of these tracks are on this iPhone, and how many could be.
    func downloadState(of tracks: [MediaItem]) -> (done: Int, loading: Int, total: Int) {
        let loadable = tracks.filter { $0.plexRatingKey != nil || downloads.record(for: $0) != nil }
        return (loadable.filter { downloads.record(for: $0) != nil }.count, loadable.filter { downloads.isDownloading($0) }.count, loadable.count)
    }

    /// Loads tracks from Plex, a few lookups at a time; the files then come in the background.
    /// `collection` is the album or playlist they were loaded with, to find them again together.
    func downloadFromPlex(_ tracks: [MediaItem], collection: MediaItem?) {
        let wanted = tracksToDownload(tracks)
        guard !wanted.isEmpty else { return }
        guard plex.isSignedIn else {
            for track in wanted { downloads.fail(track, String(localized: "Sign in to Plex in Settings to download music.")) }
            return
        }
        for track in wanted { downloads.prepare(track) }
        Task {
            let server: PlexServerClient
            do {
                server = try await plex.client()
            } catch {
                for track in wanted { downloads.fail(track, error.localizedDescription) }
                return
            }
            let outcomes = await boundedMap(wanted, width: 4) { track in
                try await server.part(ratingKey: track.plexRatingKey ?? "")
            }
            for (track, outcome) in zip(wanted, outcomes) {
                // Cancelled while its file was looked up.
                guard downloads.isDownloading(track) else { continue }
                switch outcome {
                case .success(let part):
                    downloads.cancel(track)
                    downloads.download(track, podcast: collection, request: server.downloadRequest(part), format: part.format)
                case .failure(let error):
                    downloads.fail(track, error.localizedDescription)
                }
            }
        }
    }

    func removeDownloads(_ tracks: [MediaItem]) {
        for track in tracks where downloads.record(for: track) != nil || downloads.isDownloading(track) { downloads.remove(track) }
    }

    /// Downloaded music, grouped by the album or playlist it was loaded with, newest first.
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

    /// Plays downloaded tracks on this iPhone without the server.
    func playDownloaded(_ records: [DownloadRecord], startingAt start: Int = 0, shuffled: Bool = false) {
        guard !records.isEmpty else { return }
        if isLocalPlaying { localTransport(.pause) }
        if let local = localPlayer, client != nil, selectedPlayerId != local.playerId {
            localStore.prefersLocal = true
            selectedPlayerId = local.playerId
        }
        let list = shuffled ? records.shuffled() : records
        phoneInFront = true
        offline.play(list, startingAt: shuffled ? 0 : start)
    }

    /// Plays from a downloaded album or playlist when this iPhone plays anyway or the server is out of reach.
    func playDownloaded(_ tracks: [MediaItem], from track: MediaItem) -> Bool {
        guard client == nil || selectedPlayerId == nil || selectedPlayerId == localPlayerId else { return false }
        let records = tracks.compactMap { downloads.record(for: $0) }
        guard let start = records.firstIndex(where: { $0.item.isSame(as: track) || $0.item.uri == track.uri }) else { return false }
        playDownloaded(records, startingAt: start)
        return true
    }

    func playOffline(_ item: MediaItem) -> Bool {
        guard let record = downloads.record(for: item),
              client == nil || selectedPlayerId == nil || selectedPlayerId == localPlayerId else { return false }
        let state = playState(for: item)
        let start = state.fullyPlayed == true ? 0 : Double(state.resumePositionMs ?? 0) / 1000
        if isLocalPlaying { localTransport(.pause) }
        offline.play(record, file: downloads.fileURL(of: record), from: start)
        return true
    }

    /// Where an episode or book picks up: the start once heard to the end.
    private func resumePoint(of item: MediaItem) -> Double {
        guard item.mediaType != .track else { return 0 }
        let state = playState(for: item)
        return state.fullyPlayed == true ? 0 : Double(state.resumePositionMs ?? 0) / 1000
    }

    /// Plays followed episodes on this iPhone, from the download when there is one, else streamed;
    /// AirPlay carries them to other speakers.
    func playOnPhone(_ items: [MediaItem], option: QueueOption = .play, from seconds: Double? = nil) {
        let records = items.map { item in
            downloads.record(for: item) ?? DownloadRecord(item: item, podcast: feeds.podcast(of: item), fileName: "", bytes: 0, added: .now)
        }
        guard let first = records.first else { return }
        if option == .next || option == .add, offline.isActive {
            offline.enqueue(records, next: option == .next)
            return
        }
        if isLocalPlaying { localTransport(.pause) }
        phoneInFront = true
        if records.count == 1, let fileOf = offline.fileOf {
            offline.play(first, file: fileOf(first), from: seconds ?? resumePoint(of: first.item))
        } else {
            offline.play(records)
        }
    }

    /// The artist of a track, the show of an episode, the author of a book.
    func offlineSubtitle(_ record: DownloadRecord) -> String {
        record.item.mediaType == .podcastEpisode ? (record.podcast?.name ?? "") : record.item.subtitle
    }

    private func heardOffline(_ item: MediaItem, seconds: Int, finished: Bool) {
        if item.isFromFeed {
            return feeds.setState(PlayState(resumePositionMs: finished ? 0 : seconds * 1000, fullyPlayed: finished), for: item.uri)
        }
        playStates[item.uri] = PlayState(resumePositionMs: finished ? 0 : seconds * 1000, fullyPlayed: finished)
        outbox.record(ProgressReport(item: item, seconds: seconds, finished: finished))
        try? outbox.save(to: outboxFile)
        deliverProgress()
    }

    /// Hands what was heard offline to the server once it is reachable.
    private func deliverProgress() {
        guard !delivering, !outbox.isEmpty, let client else { return }
        delivering = true
        let waiting = outbox
        Task {
            let delivered = await client.deliver(waiting)
            for report in delivered { outbox.delivered(report) }
            try? outbox.save(to: outboxFile)
            delivering = false
        }
    }

    // MARK: Music

    /// Sources, home shelves and favorite marks of the music area.
    let music = MusicStore()

    func loadMusicSources() async {
        await music.loadSources(client: client, server: serverInfo?.serverId)
    }

    func loadMusicHome(force: Bool = false) async {
        await music.loadHome(client: client, server: serverInfo?.serverId, force: force)
    }

    /// Starts an endless mix from a track, album, artist or playlist.
    func startRadio(_ item: MediaItem) {
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        performStart { try await $0.playRadio(uris: [item.uri], queueId: queueId) }
    }

    /// Plays a container from one of its tracks, so the server queues the rest in its own order.
    func play(_ container: MediaItem, from track: MediaItem) {
        play([container], startingAt: track)
    }

    func toggleFavorite(_ item: MediaItem) {
        let wanted = !music.isFavorite(item)
        music.markFavorite(item, wanted)
        guard let client else { music.markFavorite(item, !wanted); errorMessage = MAError.notConnected.localizedDescription; return }
        Task {
            do {
                try await client.setFavorite(item, wanted)
            } catch {
                music.markFavorite(item, !wanted)
                errorMessage = error.localizedDescription
            }
        }
    }

    func addToLibrary(_ item: MediaItem) {
        music.markAdded(item)
        perform { try await $0.addToLibrary(item) }
    }

    /// Bars for the waveform scrubber, with a note on whether the server measured them.
    func waveform(for item: MediaItem, count: Int) async -> WaveformSamples {
        if let client { return await client.waveformSamples(for: item, count: count) }
        return WaveformSamples(values: WaveformSamples.decorative(seed: item.uri, count: count), isMeasured: false)
    }

    /// Bar heights from 0 to 1 for the waveform scrubber.
    func waveformSamples(for item: MediaItem, count: Int) async -> [Float] {
        await waveform(for: item, count: count).values
    }

    // MARK: Claude

    struct AssistantLine: Identifiable, Equatable {
        enum Kind { case person, claude, failure }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    @ObservationIgnored private let claudeKeys = ClaudeKeyStore()
    @ObservationIgnored private var assistant: ClaudeAssistant?
    private(set) var assistantLines: [AssistantLine] = []
    private(set) var assistantWorking = false
    private(set) var hasClaudeKey = ClaudeKeyStore().key?.isEmpty == false

    func saveClaudeKey(_ key: String) {
        claudeKeys.save(key)
        hasClaudeKey = claudeKeys.key?.isEmpty == false
        assistant = nil
    }

    /// Hands a wish to Claude, which searches and plays through the server with the person's own key.
    func askClaude(_ text: String) async {
        let wish = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wish.isEmpty, !assistantWorking else { return }
        assistantLines.append(AssistantLine(kind: .person, text: wish))
        guard let key = claudeKeys.key, !key.isEmpty else {
            assistantLines.append(AssistantLine(kind: .failure, text: ClaudeError.missingKey.localizedDescription))
            return
        }
        let assistant = assistant ?? ClaudeAssistant(key: key, tools: MusicAssistantTools { [weak self] in
            await MainActor.run { (self?.client, self?.selectedPlayerId) }
        })
        self.assistant = assistant
        assistantWorking = true
        defer { assistantWorking = false }
        do {
            let answer = try await assistant.send(wish, situation: assistantSituation)
            assistantLines.append(AssistantLine(kind: .claude, text: answer.isEmpty ? String(localized: "Done.") : answer))
        } catch {
            assistantLines.append(AssistantLine(kind: .failure, text: error.localizedDescription))
        }
    }

    func resetAssistant() {
        assistant = nil
        assistantLines = []
    }

    /// The moment the wish is made in: chosen speaker and what plays, so "louder" or "something else" make sense.
    private var assistantSituation: String {
        var lines = ["Chosen speaker: \(selectedPlayer?.name ?? "none")"]
        if let now = nowPlaying {
            lines.append("Playing there: \(now.title)\(now.subtitle.isEmpty ? "" : " – \(now.subtitle)") (\(isPlaying ? "playing" : "paused"))")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Widget

    private func publishSnapshot() {
        guard let player = selectedPlayer else { return }
        let now = nowPlaying
        let queue = currentQueue
        var snapshot = NowPlayingSnapshot(
            playerId: player.playerId, queueId: player.queueId, playerName: player.name,
            title: now?.title, subtitle: now?.subtitle,
            state: queue?.state ?? player.playbackState,
            elapsed: queue?.position() ?? 0, duration: now?.duration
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
        guard let data = await ArtworkLoader.shared.data(for: url, token: token),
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
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
    }
}

/// Display data for the current item.
struct NowPlaying: Equatable {
    let title: String
    let subtitle: String
    let artwork: URL?
    let duration: Double?
    let mediaType: MediaType

    /// Spoken-word items get skip buttons instead of next and previous.
    var isSpokenWord: Bool { mediaType == .audiobook || mediaType == .podcastEpisode }
}
