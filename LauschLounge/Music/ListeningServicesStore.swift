import Foundation
import Observation
import LauschLoungeKit

/// ListenBrainz and Last.fm: what plays goes there too, whichever server it comes from.
@MainActor
@Observable
final class ListeningServicesStore {
    private(set) var listenBrainzUser: String?
    private(set) var lastFMUser: String?

    @ObservationIgnored private let listenBrainzToken = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.listenbrainz"))
    @ObservationIgnored private let lastFMSession = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.lastfm"))
    private static let listenBrainzKey = "listenbrainz.user"
    private static let lastFMKey = "lastfm.user"

    /// The app's own Last.fm key and secret come in at build time and never live in the source.
    @ObservationIgnored private let lastFMApp: (key: String, secret: String)? = {
        let info = Bundle.main.infoDictionary
        // Keys under the earlier name, as the build fills them in.
        guard let key = info?["LampionLastFMKey"] as? String, let secret = info?["LampionLastFMSecret"] as? String,
              !key.isEmpty, !secret.isEmpty, !key.hasPrefix("$(") else { return nil }
        return (key, secret)
    }()

    init() {
        listenBrainzUser = ActiveProfile.defaults.string(forKey: Self.listenBrainzKey)
        lastFMUser = ActiveProfile.defaults.string(forKey: Self.lastFMKey)
    }

    var offersLastFM: Bool { lastFMApp != nil }

    // MARK: Accounts

    /// Checks the token with ListenBrainz before keeping it; returns a message when it fails.
    func connectListenBrainz(token: String) async -> String? {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let (data, _) = try await URLSession.shared.data(for: ListenBrainz.validateRequest(token: clean))
            let name = try ListenBrainz.userName(from: data)
            listenBrainzToken.save(clean)
            ActiveProfile.defaults.set(name, forKey: Self.listenBrainzKey)
            listenBrainzUser = name
            return nil
        } catch MAError.invalidCredentials {
            return String(localized: "ListenBrainz does not know this token.")
        } catch {
            return error.localizedDescription
        }
    }

    func disconnectListenBrainz() {
        listenBrainzToken.save("")
        ActiveProfile.defaults.removeObject(forKey: Self.listenBrainzKey)
        listenBrainzUser = nil
    }

    /// Signs in once; only the session key is kept, not the password.
    func connectLastFM(user: String, password: String) async -> String? {
        guard let app = lastFMApp else { return nil }
        do {
            let request = LastFM.sessionRequest(user: user.trimmingCharacters(in: .whitespaces), password: password, key: app.key, secret: app.secret)
            let (data, _) = try await URLSession.shared.data(for: request)
            let session = try LastFM.session(from: data)
            lastFMSession.save(session.key)
            ActiveProfile.defaults.set(session.name, forKey: Self.lastFMKey)
            lastFMUser = session.name
            return nil
        } catch MAError.invalidCredentials {
            return String(localized: "Last.fm does not accept this name and password.")
        } catch {
            return error.localizedDescription
        }
    }

    func disconnectLastFM() {
        lastFMSession.save("")
        ActiveProfile.defaults.removeObject(forKey: Self.lastFMKey)
        lastFMUser = nil
    }

    // MARK: Listening

    func playingNow(_ item: MediaItem) {
        guard let track = ScrobbleTrack(item) else { return }
        if listenBrainzUser != nil, let token = listenBrainzToken.value, !token.isEmpty {
            send(ListenBrainz.submitRequest(token: token, track: track, listenedAt: nil), check: nil)
        }
        if lastFMUser != nil, let app = lastFMApp, let session = lastFMSession.value, !session.isEmpty {
            send(LastFM.nowPlayingRequest(track: track, key: app.key, secret: app.secret, session: session), check: LastFM.check)
        }
    }

    func heard(_ item: MediaItem, at date: Date) {
        guard let track = ScrobbleTrack(item) else { return }
        if listenBrainzUser != nil, let token = listenBrainzToken.value, !token.isEmpty {
            send(ListenBrainz.submitRequest(token: token, track: track, listenedAt: date), check: nil)
        }
        if lastFMUser != nil, let app = lastFMApp, let session = lastFMSession.value, !session.isEmpty {
            send(LastFM.scrobbleRequest(track: track, at: date, key: app.key, secret: app.secret, session: session), check: LastFM.check)
        }
    }

    /// Fire and forget; a failure goes into the playback journal, the music plays on.
    private func send(_ request: URLRequest, check: (@Sendable (Data) throws -> Void)?) {
        let host = request.url?.host() ?? ""
        Task.detached {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                try check?(data)
                if !(200..<300).contains(status) { throw MAError.server(code: status, details: "HTTP \(status)") }
            } catch {
                await PlaybackRecorder.shared.note(.app, "\(host): \(error.localizedDescription)")
            }
        }
    }
}
