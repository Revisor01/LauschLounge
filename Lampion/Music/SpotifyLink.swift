import AuthenticationServices
import Foundation
import Observation
import UIKit
import LampionKit

/// Spotify through its Web API: the library to browse, and Spotify Connect to play in the Spotify app.
/// The person registers their own app at Spotify and enters its client ID; Spotify allows that for personal use.
@MainActor
@Observable
final class SpotifyLink: NSObject {
    private(set) var isSignedIn: Bool
    private(set) var playback: Spotify.PlaybackState?
    private(set) var signInError: String?
    /// Set when Spotify was started from Lampion after the iPhone's own player, so it is what the app shows.
    var startedLast = false
    var clientId: String {
        didSet { UserDefaults.standard.set(clientId, forKey: Self.clientIdKey) }
    }

    /// Called whenever the playback state changes.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let keychain = KeychainItem(service: "de.godsapp.lampion.spotify")
    @ObservationIgnored private var token: Spotify.Token?
    @ObservationIgnored private var refreshing: Task<Spotify.Token, Error>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var receivedAt = Date.distantPast
    @ObservationIgnored private var session: ASWebAuthenticationSession?

    static let redirectURI = "lampion://spotify-callback"
    private static let clientIdKey = "spotify.clientId"

    override init() {
        clientId = UserDefaults.standard.string(forKey: Self.clientIdKey) ?? ""
        let stored = KeychainItem(service: "de.godsapp.lampion.spotify").value
            .flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode(Spotify.Token.self, from: $0) }
        token = stored
        isSignedIn = stored != nil
        super.init()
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
            isSignedIn = true
            await refreshPlayback()
        } catch {
            signInError = Self.message(for: error)
        }
    }

    func signOut() {
        pollTask?.cancel()
        token = nil
        keychain.save("")
        isSignedIn = false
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
            let state = try await client.playbackState()
            receivedAt = .now
            if state != playback {
                playback = state
                onChange?()
            }
            if state?.isPlaying == true { keepPolling() }
        } catch {
            if case SpotifyError.unauthorized = error { signOut() }
        }
    }

    /// Asks every few seconds while Spotify plays, so title and position follow what happens in its app.
    private func keepPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, UIApplication.shared.applicationState == .active else { break }
                await self.refreshPlayback()
                if self.playback?.isPlaying != true { break }
            }
            self?.pollTask = nil
        }
    }

    /// Plays in the Spotify app: an album or playlist as a whole, or single tracks.
    func play(_ items: [MediaItem], startingAt start: MediaItem?, context: MediaItem?, shuffle: Bool, onError: @escaping (String) -> Void) {
        startedLast = true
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

    /// The device that plays: the active one, else this iPhone's Spotify app, else any.
    private func targetDevice() async throws -> String? {
        if playback?.device?.isActive == true, let id = playback?.device?.deviceId { return id }
        let devices = try await client.devices().filter { !$0.isRestricted && $0.deviceId != nil }
        if let active = devices.first(where: \.isActive) { return active.deviceId }
        if let phone = devices.first(where: { $0.type == "Smartphone" }) ?? devices.first { return phone.deviceId }
        throw SpotifyError.http(status: 404, message: nil, reason: "NO_ACTIVE_DEVICE")
    }

    func pause() {
        send(Spotify.pause(), optimistic: false)
    }

    func transport(_ command: TransportCommand) {
        switch command {
        case .play: send(Spotify.play(), optimistic: true)
        case .pause, .stop: send(Spotify.pause(), optimistic: false)
        case .playPause: isPlaying ? send(Spotify.pause(), optimistic: false) : send(Spotify.play(), optimistic: true)
        case .next: send(Spotify.next(), optimistic: nil)
        case .previous: send(Spotify.previous(), optimistic: nil)
        }
    }

    func seek(to seconds: Double) {
        send(Spotify.seek(positionMs: Int(seconds * 1000)), optimistic: nil)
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
        switch error as? SpotifyError {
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
