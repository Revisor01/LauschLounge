import Foundation
import Observation
import LampionKit

/// A Jellyfin server: address and user in the settings, the token from signing in in the keychain; the password is not kept.
@MainActor
@Observable
final class JellyfinLink {
    private(set) var server: URL?
    private(set) var user: String?
    private(set) var isConnected: Bool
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


    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        user = ActiveProfile.defaults.string(forKey: Self.userKey)
        audiobooks = ActiveProfile.defaults.object(forKey: Self.audiobooksKey) as? Bool
        isConnected = stored != nil && KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.jellyfin")).value?.isEmpty == false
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
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUser = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), parts.host != nil else {
            return String(localized: "This address does not look right.")
        }
        parts.fragment = nil
        parts.query = nil
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        // Whoever copies the address from the browser often brings the web app's path along.
        if parts.path.hasSuffix("/web") { parts.path.removeLast(4) }
        guard let url = parts.url else { return String(localized: "This address does not look right.") }
        let session: Jellyfin.Session
        do {
            session = try await JellyfinClient.signIn(base: url, user: cleanUser, password: password, deviceId: deviceId)
        } catch MAError.invalidCredentials {
            return String(localized: "The server does not accept this name and password.")
        } catch {
            return error.localizedDescription
        }
        ActiveProfile.defaults.set(url.absoluteString, forKey: Self.serverKey)
        ActiveProfile.defaults.set(cleanUser, forKey: Self.userKey)
        ActiveProfile.defaults.set(session.userId, forKey: Self.userIdKey)
        keychain.save(session.token)
        server = url
        user = cleanUser
        isConnected = true
        return nil
    }

    func remove() {
        keychain.save("")
        for key in [Self.serverKey, Self.userKey, Self.userIdKey, Self.audiobooksKey] { ActiveProfile.defaults.removeObject(forKey: key) }
        server = nil
        user = nil
        audiobooks = nil
        isConnected = false
    }
}
