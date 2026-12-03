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
    private var isActive = true
    private let store = AccountStore()
    private var lastSnapshot: NowPlayingSnapshot?
    private var widgetArtwork: (url: URL, data: Data)?

    init() {
        account = store.account
        selectedPlayerId = store.selectedPlayerId
        state = account == nil ? .signedOut : .connecting
    }

    // MARK: Derived state

    var address: ServerAddress? { account?.address }

    var token: String? { store.token() }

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
        guard let player = selectedPlayer else { return nil }
        let queue = currentQueue
        if let item = queue?.currentItem {
            return NowPlaying(
                title: item.title, subtitle: item.subtitle,
                artwork: item.artwork.flatMap { address?.imageURL(for: $0, size: 600) },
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
        (currentQueue?.state ?? selectedPlayer?.playbackState) == .playing
    }

    // MARK: Account

    func signIn(account: Account, token: String) throws {
        try store.save(account, token: token)
        self.account = account
        state = .connecting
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
        account = nil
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
        let connection = MAConnection(address: account.address, token: token)
        self.connection = connection
        do {
            serverInfo = try await connection.connect()
            let client = MAClient(sender: connection)
            async let loadedPlayers = client.players()
            async let loadedQueues = client.queues()
            let (players, queues) = try await (loadedPlayers, loadedQueues)
            guard self.connection === connection else { return }
            self.client = client
            self.players = Dictionary(players.map { ($0.playerId, $0) }, uniquingKeysWith: { _, last in last })
            self.queues = Dictionary(queues.map { ($0.queueId, $0) }, uniquingKeysWith: { _, last in last })
            state = .connected
            reconnectAttempt = 0
            if selectedPlayer == nil { selectedPlayerId = preferredPlayerId() }
            publishSnapshot()
            listen(to: connection)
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

    func play(_ item: MediaItem, option: QueueOption = .play) {
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        perform { try await $0.play(item, queueId: queueId, option: option) }
    }

    func play(_ items: [MediaItem], startingAt item: MediaItem? = nil, option: QueueOption = .replace) {
        guard let queueId = selectedPlayer?.queueId else { errorMessage = String(localized: "Choose a speaker first."); return }
        let uris = items.map(\.uri)
        perform { try await $0.play(uris: uris, queueId: queueId, option: option, startItem: item?.uri) }
    }

    func transport(_ command: MAClient.QueueCommand) {
        guard let queueId = selectedPlayer?.queueId else { return }
        perform { try await $0.queue(command, queueId: queueId) }
    }

    func seek(to seconds: Double) {
        guard let queueId = selectedPlayer?.queueId else { return }
        if let queue = queues[queueId] { queues[queueId] = queue.withElapsedTime(seconds) }
        perform { try await $0.seek(queueId: queueId, to: seconds) }
    }

    func skip(seconds: Int) {
        guard let queueId = selectedPlayer?.queueId else { return }
        perform { try await $0.skip(queueId: queueId, seconds: seconds) }
    }

    func setVolume(_ level: Int, for playerId: String) {
        perform { try await $0.setVolume(playerId: playerId, level: level) }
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

    /// Moves what plays on the chosen player to another one and follows it.
    func transfer(to target: Player) {
        guard let source = selectedPlayer, source.playerId != target.playerId else { return }
        let sourceQueue = source.queueId
        selectedPlayerId = target.playerId
        perform { try await $0.transfer(from: sourceQueue, to: target.queueId) }
    }

    // MARK: Local playback

    // MARK: Spoken word

    // MARK: Music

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
