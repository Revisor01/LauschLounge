import AuthenticationServices
import Foundation
import Observation
import UIKit
import LampionKit

/// Spotify in one of two ways: through one's own bridge, a receiver on a server whose sound comes to the iPhone as a stream,
/// or through the Web API with an app the person registers at Spotify, which plays in the Spotify app.
@MainActor
@Observable
final class SpotifyLink: NSObject {
    private(set) var hasWebToken: Bool
    /// The bridge, once its address and key are saved; it then takes the place of the Web API.
    private(set) var bridge: SpotifyBridge?
    /// The code to pair the bridge with an account, while it waits for one.
    private(set) var pairing: SpotifyBridge.PairingCode?
    private(set) var bridgeError: String?
    private(set) var playback: Spotify.PlaybackState?
    private(set) var signInError: String?
    /// Set when Spotify was started from Lampion after the iPhone's own player, so it is what the app shows.
    var startedLast = false
    var clientId: String {
        didSet { UserDefaults.standard.set(clientId, forKey: Self.clientIdKey) }
    }

    /// Called whenever the playback state changes.
    @ObservationIgnored var onChange: (() -> Void)?
    /// With the bridge, its sound has to run on the iPhone while it plays: true starts the stream, false stops it.
    @ObservationIgnored var onStream: ((Bool) -> Void)?

    @ObservationIgnored private let keychain = KeychainItem(service: "de.godsapp.lampion.spotify")
    @ObservationIgnored private let bridgeKeychain = KeychainItem(service: "de.godsapp.lampion.spotify.bridge")
    @ObservationIgnored private var token: Spotify.Token?
    @ObservationIgnored private var refreshing: Task<Spotify.Token, Error>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var receivedAt = Date.distantPast
    @ObservationIgnored private var session: ASWebAuthenticationSession?

    static let redirectURI = "lampion://spotify-callback"
    private static let clientIdKey = "spotify.clientId"
    private static let bridgeAddressKey = "spotify.bridge"

    override init() {
        clientId = UserDefaults.standard.string(forKey: Self.clientIdKey) ?? ""
        let stored = KeychainItem(service: "de.godsapp.lampion.spotify").value
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode(Spotify.Token.self, from: $0) }
        token = stored
        hasWebToken = stored != nil
        if let address = UserDefaults.standard.string(forKey: Self.bridgeAddressKey), let base = URL(string: address),
           let key = KeychainItem(service: "de.godsapp.lampion.spotify.bridge").value, !key.isEmpty {
            bridge = SpotifyBridge(base: base, key: key)
        }
        super.init()
    }

    var isSignedIn: Bool { hasWebToken || bridge != nil }
    var usesBridge: Bool { bridge != nil }
    var bridgeAddress: String { bridge?.base.absoluteString ?? "" }

    // MARK: Bridge

    /// Checks address and key against the bridge and keeps them; a receiver without an account shows its pairing code.
    @discardableResult
    func saveBridge(address: String, key: String) async -> Bool {
        bridgeError = nil
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: text.hasSuffix("/") ? text : text + "/"), base.host() != nil, !key.isEmpty else {
            bridgeError = String(localized: "Enter the address and the key of your bridge.")
            return false
        }
        let candidate = SpotifyBridge(base: base, key: key)
        do {
            pairing = try await candidate.pairingCode()
        } catch {
            bridgeError = Self.message(for: error)
            return false
        }
        UserDefaults.standard.set(base.absoluteString, forKey: Self.bridgeAddressKey)
        bridgeKeychain.save(key)
        bridge = candidate
        await refreshPlayback()
        return true
    }

    /// Asks again whether the receiver has been paired meanwhile.
    func checkPairing() async {
        guard let bridge else { return }
        pairing = try? await bridge.pairingCode()
    }

    func removeBridge() {
        pollTask?.cancel()
        bridge = nil
        pairing = nil
        bridgeError = nil
        bridgeKeychain.save("")
        UserDefaults.standard.removeObject(forKey: Self.bridgeAddressKey)
        playback = nil
        startedLast = false
        onChange?()
    }

    var client: SpotifyClient {
        SpotifyClient(token: { [weak self] in
            guard let self else { throw SpotifyError.unauthorized }
            return try await self.accessToken()
        })
    }

    // MARK: Sign-in

    func signIn() {
        signInError = nil
        let id = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else {
            signInError = String(localized: "Enter the client ID of your Spotify app first.")
            return
        }
        let verifier = Spotify.PKCE.makeVerifier()
        let state = Spotify.PKCE.makeState()
        let url = Spotify.authorizeURL(clientId: id, redirectURI: Self.redirectURI, codeChallenge: Spotify.PKCE.challenge(for: verifier), state: state)
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme("lampion")) { [weak self] callback, error in
            Task { @MainActor in
                guard let self else { return }
                self.session = nil
                if let error {
                    if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { self.signInError = error.localizedDescription }
                    return
                }
                guard let callback else { return }
                await self.finish(callback: callback, state: state, verifier: verifier, clientId: id)
            }
        }
        session.presentationContextProvider = self
        self.session = session
        session.start()
    }

    private func finish(callback: URL, state: String, verifier: String, clientId: String) async {
        do {
            let code = try Spotify.authorizationCode(from: callback, expectedState: state)
            let request = Spotify.tokenRequest(code: code, redirectURI: Self.redirectURI, clientId: clientId, codeVerifier: verifier)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SpotifyError.invalidResponse }
            store(try Spotify.token(from: data))
            hasWebToken = true
            await refreshPlayback()
        } catch {
            signInError = Self.message(for: error)
        }
    }

    func signOut() {
        pollTask?.cancel()
        token = nil
        keychain.save("")
        hasWebToken = false
        guard bridge == nil else { return }
        playback = nil
        startedLast = false
        onChange?()
    }

    private func store(_ token: Spotify.Token) {
        self.token = token
        if let data = try? JSONEncoder().encode(token), let text = String(data: data, encoding: .utf8) { keychain.save(text) }
    }

    /// A valid access token; an expired one is renewed once, however many requests wait for it.
    private func accessToken() async throws -> String {
        guard let current = token else { throw SpotifyError.unauthorized }
        if !current.isExpired() { return current.accessToken }
        if let refreshing { return try await refreshing.value.accessToken }
        guard let refreshToken = current.refreshToken else { throw SpotifyError.unauthorized }
        let id = clientId
        let task = Task<Spotify.Token, Error> {
            let (data, response) = try await URLSession.shared.data(for: Spotify.refreshRequest(refreshToken: refreshToken, clientId: id))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 400 || status == 401 { throw SpotifyError.unauthorized }
            guard status == 200 else { throw SpotifyError.invalidResponse }
            return try Spotify.token(from: data, previousRefreshToken: refreshToken)
        }
        refreshing = task
        defer { refreshing = nil }
        do {
            let fresh = try await task.value
            store(fresh)
            return fresh.accessToken
        } catch SpotifyError.unauthorized {
            signOut()
            throw SpotifyError.unauthorized
        }
    }

    // MARK: Playback

    var isActive: Bool { playback?.item != nil }
    var isPlaying: Bool { playback?.isPlaying ?? false }
    var position: Double { position(at: .now) }

    /// Spotify reports the position when asked; while it plays, the time since then is added.
    func position(at date: Date) -> Double {
        guard let playback else { return 0 }
        let base = Double(playback.progressMs ?? 0) / 1000
        guard playback.isPlaying else { return base }
        let passed = max(0, date.timeIntervalSince(receivedAt))
        return min(base + passed, playback.item?.duration ?? .greatestFiniteMagnitude)
    }

    func refreshPlayback() async {
        guard isSignedIn else { return }
        do {
            let state = if let bridge {
                SpotifyBridge.playbackState(try await bridge.status())
            } else {
                try await client.playbackState()
            }
            receivedAt = .now
            if state != playback {
                playback = state
                onChange?()
            }
            if state?.isPlaying == true { keepPolling() }
        } catch {
            if case SpotifyError.unauthorized = error, bridge == nil { signOut() }
        }
    }

    /// Asks every few seconds while Spotify plays, so title and position follow; the bridge's sound plays here, so it is asked in the background too.
    private func keepPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.usesBridge == true ? 3 : 5))
                guard let self, !Task.isCancelled, self.usesBridge || UIApplication.shared.applicationState == .active else { break }
                await self.refreshPlayback()
                if self.playback?.isPlaying != true { break }
            }
            self?.pollTask = nil
        }
    }

    /// Plays in the Spotify app: an album or playlist as a whole, or single tracks.
    func play(_ items: [MediaItem], startingAt start: MediaItem?, context: MediaItem?, shuffle: Bool, onError: @escaping (String) -> Void) {
        startedLast = true
        if let bridge { return playOnBridge(bridge, items, startingAt: start, context: context, shuffle: shuffle, onError: onError) }
        Task {
            do {
                let device = try await targetDevice()
                if shuffle != (playback?.shuffle ?? false) {
                    try? await client.perform(Spotify.shuffle(shuffle, deviceId: device))
                }
                let request: Spotify.Request
                if let context, context.mediaType == .album || context.mediaType == .playlist {
                    request = Spotify.play(deviceId: device, contextURI: context.uri, offset: (start ?? (shuffle ? nil : items.first)).map { .uri($0.uri) })
                } else {
                    let uris = items.filter { $0.mediaType == .track }.map(\.uri)
                    let index = start.flatMap { wanted in uris.firstIndex(of: wanted.uri) } ?? 0
                    request = Spotify.play(deviceId: device, uris: Array(uris.prefix(100)), offset: .position(min(index, 99)))
                }
                try await client.perform(request)
                try? await Task.sleep(for: .milliseconds(600))
                await refreshPlayback()
            } catch {
                onError(Self.message(for: error))
            }
        }
    }

    /// A whole album, playlist, artist or the liked songs plays as its context; loose tracks play one after another from the queue.
    private func playOnBridge(_ bridge: SpotifyBridge, _ items: [MediaItem], startingAt start: MediaItem?, context: MediaItem?, shuffle: Bool, onError: @escaping (String) -> Void) {
        let tracks = items.filter { $0.mediaType == .track }
        let first = start ?? (shuffle ? tracks.randomElement() : tracks.first)
        onStream?(true)
        Task {
            do {
                try await bridge.send(.shuffle(shuffle))
                if let context, context.uri.hasPrefix("spotify:"), context.mediaType != .track {
                    try await bridge.send(.play(uri: context.uri, skipTo: first?.uri, positionMs: 0))
                } else if let first {
                    try await bridge.send(.play(uri: first.uri, skipTo: nil, positionMs: 0))
                    for track in tracks.prefix(100) where track.uri != first.uri {
                        try await bridge.send(.addToQueue(uri: track.uri))
                    }
                }
                try? await Task.sleep(for: .milliseconds(600))
                await refreshPlayback()
            } catch {
                onError(Self.message(for: error))
            }
        }
    }

    /// The device that plays: the active one, else this iPhone's Spotify app, else any.
    private func targetDevice() async throws -> String? {
        if playback?.device?.isActive == true, let id = playback?.device?.deviceId { return id }
        let devices = try await client.devices().filter { !$0.isRestricted && $0.deviceId != nil }
        if let active = devices.first(where: \.isActive) { return active.deviceId }
        if let phone = devices.first(where: { $0.type == "Smartphone" }) ?? devices.first { return phone.deviceId }
        throw SpotifyError.http(status: 404, message: nil, reason: "NO_ACTIVE_DEVICE")
    }

    func pause() {
        if bridge != nil { return transport(.pause) }
        send(Spotify.pause(), optimistic: false)
    }

    func transport(_ command: TransportCommand) {
        if let bridge { return bridgeTransport(bridge, command) }
        switch command {
        case .play: send(Spotify.play(), optimistic: true)
        case .pause, .stop: send(Spotify.pause(), optimistic: false)
        case .playPause: isPlaying ? send(Spotify.pause(), optimistic: false) : send(Spotify.play(), optimistic: true)
        case .next: send(Spotify.next(), optimistic: nil)
        case .previous: send(Spotify.previous(), optimistic: nil)
        }
    }

    var shuffleOn: Bool { playback?.shuffle ?? false }
    var repeatState: RepeatMode { playback?.repeatMode ?? .off }

    func setShuffle(_ on: Bool) {
        if let bridge { return sendToBridge(bridge, .shuffle(on), optimistic: nil) }
        send(Spotify.shuffle(on), optimistic: nil)
    }

    /// Off, then the whole album or playlist, then the one track.
    func cycleRepeat() {
        let next: RepeatMode = switch repeatState {
        case .off, .unknown: .all
        case .all: .one
        case .one: .off
        }
        if let bridge {
            sendToBridge(bridge, .repeatTrack(next == .one), optimistic: nil)
            sendToBridge(bridge, .repeatContext(next == .all), optimistic: nil)
            return
        }
        send(Spotify.repeatMode(next), optimistic: nil)
    }

    func seek(to seconds: Double) {
        if let bridge { return sendToBridge(bridge, .seek(positionMs: Int(seconds * 1000)), optimistic: nil) }
        send(Spotify.seek(positionMs: Int(seconds * 1000)), optimistic: nil)
    }

    private func bridgeTransport(_ bridge: SpotifyBridge, _ command: TransportCommand) {
        let playing = switch command {
        case .play: true
        case .pause, .stop: false
        case .playPause: !isPlaying
        case .next, .previous: isPlaying
        }
        switch command {
        case .play, .pause, .stop, .playPause: sendToBridge(bridge, playing ? .resume : .pause, optimistic: playing)
        case .next: sendToBridge(bridge, .next, optimistic: nil)
        case .previous: sendToBridge(bridge, .previous, optimistic: nil)
        }
    }

    /// The stream follows the bridge: it stops with a pause and starts fresh on resume, so no old sound waits in its buffer.
    private func sendToBridge(_ bridge: SpotifyBridge, _ command: SpotifyBridge.Command, optimistic playing: Bool?) {
        if let playing {
            onStream?(playing)
            if let current = playback {
                playback = current.with(isPlaying: playing, progressMs: Int(position * 1000))
                receivedAt = .now
                onChange?()
            }
        }
        Task {
            try? await bridge.send(command)
            try? await Task.sleep(for: .milliseconds(500))
            await refreshPlayback()
        }
    }

    /// Sends a command; the shown state flips at once and is checked against Spotify a moment later.
    private func send(_ request: Spotify.Request, optimistic playing: Bool?) {
        if let playing, let current = playback {
            playback = current.with(isPlaying: playing, progressMs: Int(position * 1000))
            receivedAt = .now
            onChange?()
        }
        Task {
            try? await client.perform(request)
            try? await Task.sleep(for: .milliseconds(500))
            await refreshPlayback()
        }
    }

    // MARK: Messages

    static func message(for error: Error) -> String {
        switch error as? SpotifyBridgeError {
        case .unauthorized: return String(localized: "The bridge does not accept this key.")
        case .receiverUnreachable: return String(localized: "The bridge answers, but its Spotify receiver does not run.")
        case .http(let status, _): return String(localized: "The bridge answered with error \(String(status)).")
        case nil: break
        }
        return switch error as? SpotifyError {
        case .http(_, _, "NO_ACTIVE_DEVICE"):
            String(localized: "Open the Spotify app once, then try again; Spotify plays only on a device where it runs.")
        case .http(_, _, "PREMIUM_REQUIRED"), .http(403, _, _):
            String(localized: "Spotify allows playing from other apps only with Premium.")
        case .unauthorized:
            String(localized: "Please sign in to Spotify again.")
        case .rateLimited:
            String(localized: "Spotify asks to wait a moment.")
        case .authorizationDenied:
            String(localized: "Spotify sign-in was declined.")
        default:
            error.localizedDescription
        }
    }
}

extension SpotifyLink: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

private extension Spotify.PlaybackState {
    func with(isPlaying: Bool, progressMs: Int) -> Spotify.PlaybackState {
        Spotify.PlaybackState(
            device: device, isPlaying: isPlaying, progressMs: progressMs, shuffle: shuffle, repeatMode: repeatMode,
            context: context, currentlyPlayingType: currentlyPlayingType, item: item, timestamp: timestamp
        )
    }
}
