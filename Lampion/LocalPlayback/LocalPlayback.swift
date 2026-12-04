import AVFoundation
import UIKit
import LampionKit

/// Makes this device a player of the server: holds the Sendspin connection and feeds the audio output.
@MainActor
@Observable
final class LocalPlayback {
    enum Status: Equatable {
        case off, connecting, ready, unavailable
    }

    private(set) var status: Status = .off
    private(set) var isStreaming = false

    @ObservationIgnored weak var model: AppModel?
    @ObservationIgnored let lockScreen = NowPlayingCenter()
    /// The volume of this device: the side buttons, the app and the server all set this one.
    let systemVolume = SystemVolume()
    @ObservationIgnored private let store = LocalPlayerStore()
    @ObservationIgnored private let output = LocalAudioOutput()
    @ObservationIgnored private var connection: SendspinConnection?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var target: Target?
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var inForeground = true
    @ObservationIgnored private var wantsAudio = false
    @ObservationIgnored private var needsPairing = false
    @ObservationIgnored private var pairingTried = false
    @ObservationIgnored private var resumesAfterInterruption = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private struct Target: Equatable {
        let url: URL
        let token: String
    }

    init(model: AppModel) {
        self.model = model
        output.setMuted(store.muted)
        systemVolume.onChange = { [weak self] level in self?.deviceVolumeChanged(level) }
        lockScreen.handler = { [weak model] in model?.localRemote($0) }
        observe()
    }

    /// The name the server lists this device under.
    static var deviceName: String {
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "iPhone" : name
    }

    // MARK: Connection

    /// Connects, or reconnects when the server or the sign-in changed.
    func start(url: URL, token: String) {
        let next = Target(url: url, token: token)
        // The server ties an API connection to this player only when the player connects after it.
        if connection != nil, target != next || !isStreaming { close() }
        target = next
        if connection == nil { open() }
    }

    /// Disconnects and gives the audio session back.
    func stop() {
        target = nil
        wantsAudio = false
        close()
        output.stop()
        lockScreen.update(nil, token: { _ in nil })
        status = .off
    }

    /// Claims the audio session and reconnects, for a play command that arrives while the app sleeps.
    func prepareForPlayback() {
        wantsAudio = true
        try? output.activate()
        if connection == nil { open() }
    }

    /// Waits until the server can play here; false when that takes too long.
    func waitUntilReady(seconds: Double = 6) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while status != .ready, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return status == .ready
    }

    private func open() {
        guard let target else { return }
        reconnectTask?.cancel()
        if status != .unavailable { status = .connecting }
        let configuration = SendspinSession.Configuration(
            name: Self.deviceName,
            // The server lists a client with this product name as an app player with its own queue.
            deviceInfo: SendspinDeviceInfo(
                productName: "Mobile Application", manufacturer: "Apple",
                softwareVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
            ),
            proxyToken: target.token
        )
        let session = SendspinSession(
            configuration: configuration, credentials: store.credentials(), volume: systemVolume.level, muted: store.muted
        )
        let queue = output.queue
        let connection = SendspinConnection(
            url: target.url, session: session,
            stream: { queue.apply($0, seconds: LocalAudioOutput.bufferSeconds) },
            audio: { queue.append($0) }
        )
        self.connection = connection
        needsPairing = false
        eventTask = Task { [weak self] in
            for await event in connection.events {
                self?.handle(event, from: connection)
            }
        }
        Task { await connection.run() }
    }

    private func close() {
        reconnectTask?.cancel()
        eventTask?.cancel()
        let old = connection
        connection = nil
        Task { await old?.disconnect() }
        isStreaming = false
        output.pause()
    }

    private func scheduleReconnect() {
        // In the background only a running stream justifies staying awake, and not forever.
        guard target != nil, inForeground || (wantsAudio && attempt < 6) else {
            wantsAudio = false
            return
        }
        let delays: [Double] = [1, 2, 5, 10, 30]
        let delay = delays[min(attempt, delays.count - 1)]
        attempt += 1
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.connection == nil else { return }
            self.open()
        }
    }

    private func handle(_ event: SendspinConnection.Event, from source: SendspinConnection) {
        guard connection === source else { return }
        switch event {
        case .closed:
            connection = nil
            isStreaming = false
            output.pause()
            lockScreen.markPaused()
            status = attempt == 0 ? .connecting : .unavailable
            scheduleReconnect()
        case .session(let event):
            handle(event)
        }
    }

    private func handle(_ event: SendspinSession.Event) {
        switch event {
        case .secured(_, let paired):
            needsPairing = !paired
        case .activated(let playerActive, _):
            status = playerActive ? .ready : .unavailable
            if playerActive { attempt = 0 }
            pairIfNeeded()
        case .streamStarted(let format):
            do {
                try output.start(format: format)
                systemVolume.refresh()
                isStreaming = true
                wantsAudio = true
            } catch {
                model?.errorMessage = error.localizedDescription
                model?.localTransport(.pause)
            }
        case .streamCleared:
            output.release()
        case .streamEnded:
            isStreaming = false
            wantsAudio = false
            output.pause()
        case .volume(let level):
            store.volume = level
            if level != systemVolume.level { systemVolume.set(level) }
        case .muted(let muted):
            store.muted = muted
            output.setMuted(muted)
        case .credentials(let credentials):
            store.save(credentials)
        case .paired:
            needsPairing = false
        case .clock, .serverName, .group:
            break
        }
    }

    /// Asks the server for a lasting key once per launch; without one it still lets this device play.
    private func pairIfNeeded() {
        guard needsPairing, !pairingTried, status == .ready, let token = store.credentials().pairingToken else { return }
        pairingTried = true
        model?.pairLocalPlayer(token)
    }

    /// Sets this device's volume from the app; the change reaches the server like one from the buttons.
    func setVolume(_ level: Int) {
        systemVolume.set(level)
        deviceVolumeChanged(systemVolume.level)
    }

    private func deviceVolumeChanged(_ level: Int) {
        store.volume = level
        let muted = store.muted
        let connection = connection
        Task { await connection?.setVolume(level, muted: muted) }
    }

    // MARK: System events

    private func observe() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.enteredBackground() }
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.enteredForeground() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            let info = note.userInfo
            let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            Task { @MainActor in self?.interrupted(type, shouldResume: options.contains(.shouldResume)) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            Task { @MainActor in self?.routeChanged(reason) }
        })
    }

    private func enteredBackground() {
        inForeground = false
        guard !isStreaming, model?.isLocalPlaying != true else { return }
        wantsAudio = false
        close()
        lockScreen.markPaused()
        if status != .unavailable { status = .off }
    }

    private func enteredForeground() {
        inForeground = true
        systemVolume.refresh()
        attempt = 0
        if connection == nil { open() }
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        switch type {
        case .began:
            guard model?.isLocalPlaying == true || isStreaming else { return }
            resumesAfterInterruption = true
            model?.localTransport(.pause)
        case .ended:
            if resumesAfterInterruption, shouldResume { model?.localRemote(.play) }
            resumesAfterInterruption = false
        default:
            break
        }
    }

    private func routeChanged(_ reason: AVAudioSession.RouteChangeReason?) {
        output.refreshLatency()
        // Unplugged headphones must not turn into music from the speaker.
        guard reason == .oldDeviceUnavailable, model?.isLocalPlaying == true || isStreaming else { return }
        output.hold()
        model?.localTransport(.pause)
    }
}
