import Foundation
import Observation
import LauschLoungeKit

/// A Jellyfin server: address and user in the settings, the token from signing in or a dashboard key in the keychain; the password is not kept.
@MainActor
@Observable
final class JellyfinLink {
    private(set) var server: URL?
    private(set) var user: String?
    private(set) var isConnected: Bool
    private(set) var reach = ServerReach.unknown
    /// Signed in with a key from the dashboard instead of a password.
    private(set) var usesKey: Bool
    /// Whether the books of its book libraries show; nil until chosen.
    var audiobooks: Bool? {
        didSet { ActiveProfile.defaults.set(audiobooks, forKey: Self.audiobooksKey) }
    }

    @ObservationIgnored private let keychain = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.jellyfin"))
    private static let serverKey = "jellyfin.server"
    private static let userKey = "jellyfin.user"
    private static let userIdKey = "jellyfin.userId"
    private static let deviceKey = "jellyfin.device"
    private static let audiobooksKey = "jellyfin.audiobooks"
    private static let authKey = "jellyfin.auth"


    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        user = ActiveProfile.defaults.string(forKey: Self.userKey)
        audiobooks = ActiveProfile.defaults.object(forKey: Self.audiobooksKey) as? Bool
        usesKey = ActiveProfile.defaults.string(forKey: Self.authKey) == "apiKey"
        // Saved is saved: whether the token can be read just now is the check's business, not the setting's.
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
            _ = try await client.artists(start: 0, limit: 1)
            reach = .reachable
        } catch {
            reach = .failed(error)
        }
    }

    /// Jellyfin tells its sessions apart by this id, so it stays the same for this installation.
    private var deviceId: String {
        if let id = ActiveProfile.defaults.string(forKey: Self.deviceKey) { return id }
        let id = UUID().uuidString
        ActiveProfile.defaults.set(id, forKey: Self.deviceKey)
        return id
    }

    var client: JellyfinClient? {
        guard let server, let userId = ActiveProfile.defaults.string(forKey: Self.userIdKey), let token = keychain.value, !token.isEmpty else { return nil }
        return JellyfinClient(base: server, userId: userId, token: token, deviceId: deviceId)
    }

    func requireClient() throws -> JellyfinClient {
        guard let client else { throw MAError.notConnected }
        return client
    }

    /// Signs in with the server before keeping anything; returns a message when it fails.
    func save(server address: String, user name: String, password: String) async -> String? {
        let cleanUser = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.address(address) else { return String(localized: "This address does not look right.") }
        do {
            let session = try await JellyfinClient.signIn(base: url, user: cleanUser, password: password, deviceId: deviceId)
            keep(url, user: cleanUser, session: session, viaKey: false)
            return nil
        } catch MAError.invalidCredentials {
            return String(localized: "The server does not accept this name and password.")
        } catch {
            return error.localizedDescription
        }
    }

    /// Signs in with a key from the dashboard; the key opens every user, so the named one decides what shows.
    func save(server address: String, apiKey: String, user name: String) async -> String? {
        let cleanUser = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.address(address) else { return String(localized: "This address does not look right.") }
        do {
            guard let session = try await JellyfinClient.signIn(base: url, apiKey: key, user: cleanUser, deviceId: deviceId) else {
                return String(localized: "This server has no user of that name.")
            }
            keep(url, user: cleanUser, session: session, viaKey: true)
            return nil
        } catch MAError.invalidCredentials {
            return String(localized: "The server does not accept this key.")
        } catch {
            return error.localizedDescription
        }
    }

    private func keep(_ url: URL, user name: String, session: Jellyfin.Session, viaKey: Bool) {
        ActiveProfile.defaults.set(url.absoluteString, forKey: Self.serverKey)
        ActiveProfile.defaults.set(name, forKey: Self.userKey)
        ActiveProfile.defaults.set(session.userId, forKey: Self.userIdKey)
        ActiveProfile.defaults.set(viaKey ? "apiKey" : "password", forKey: Self.authKey)
        keychain.save(session.token)
        server = url
        user = name
        usesKey = viaKey
        isConnected = true
        reach = .reachable
    }

    private static func address(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), parts.host != nil else { return nil }
        parts.fragment = nil
        parts.query = nil
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        // Whoever copies the address from the browser often brings the web app's path along.
        if parts.path.hasSuffix("/web") { parts.path.removeLast(4) }
        return parts.url
    }

    func remove() {
        keychain.save("")
        for key in [Self.serverKey, Self.userKey, Self.userIdKey, Self.audiobooksKey, Self.authKey] { ActiveProfile.defaults.removeObject(forKey: key) }
        server = nil
        user = nil
        usesKey = false
        audiobooks = nil
        isConnected = false
        reach = .unknown
    }
}
