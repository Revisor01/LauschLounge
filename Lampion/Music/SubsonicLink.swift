import Foundation
import Observation
import LampionKit

/// A Subsonic server such as Navidrome: address and name in the settings, the password in the keychain.
@MainActor
@Observable
final class SubsonicLink {
    private(set) var server: URL?
    private(set) var user: String?
    /// The server's own name, such as Navidrome, for the source menu.
    private(set) var serverName: String?
    private(set) var isConnected: Bool

    @ObservationIgnored private let keychain = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.subsonic"))
    private static let serverKey = "subsonic.server"
    private static let userKey = "subsonic.user"
    private static let nameKey = "subsonic.name"

    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        user = ActiveProfile.defaults.string(forKey: Self.userKey)
        serverName = ActiveProfile.defaults.string(forKey: Self.nameKey)
        isConnected = stored != nil && KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.subsonic")).value?.isEmpty == false
    }

    var client: SubsonicClient? {
        guard let server, let user, let password = keychain.value, !password.isEmpty else { return nil }
        return SubsonicClient(base: server, user: user, password: password)
    }

    func requireClient() throws -> SubsonicClient {
        guard let client else { throw MAError.notConnected }
        return client
    }

    /// The name in the source menu: what the server calls itself, else the protocol.
    var displayName: String {
        guard let serverName, !serverName.isEmpty else { return "Subsonic" }
        return serverName.prefix(1).uppercased() + serverName.dropFirst()
    }

    /// Checks the login with the server before keeping it; returns a message when it fails.
    func save(server address: String, user name: String, password: String) async -> String? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUser = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), parts.host != nil else {
            return String(localized: "This address does not look right.")
        }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        // Whoever copies the address from the browser often brings the app's own path along.
        if parts.path.hasSuffix("/app") { parts.path.removeLast(4) }
        guard let url = parts.url else { return String(localized: "This address does not look right.") }
        let type: String?
        do {
            type = try await SubsonicClient(base: url, user: cleanUser, password: password).ping()
        } catch MAError.invalidCredentials {
            return String(localized: "The server does not accept this name and password.")
        } catch {
            return error.localizedDescription
        }
        ActiveProfile.defaults.set(url.absoluteString, forKey: Self.serverKey)
        ActiveProfile.defaults.set(cleanUser, forKey: Self.userKey)
        ActiveProfile.defaults.set(type, forKey: Self.nameKey)
        keychain.save(password)
        server = url
        user = cleanUser
        serverName = type
        isConnected = true
        return nil
    }

    func remove() {
        keychain.save("")
        for key in [Self.serverKey, Self.userKey, Self.nameKey] { ActiveProfile.defaults.removeObject(forKey: key) }
        server = nil
        user = nil
        serverName = nil
        isConnected = false
    }
}
