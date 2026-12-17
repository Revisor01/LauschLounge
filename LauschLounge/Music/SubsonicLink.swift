import Foundation
import Observation
import LauschLoungeKit

/// A Subsonic server such as Navidrome: address and name in the settings, the password or key in the keychain.
@MainActor
@Observable
final class SubsonicLink {
    private(set) var server: URL?
    private(set) var user: String?
    /// The server's own name, such as Navidrome, for the source menu.
    private(set) var serverName: String?
    private(set) var isConnected: Bool
    /// Signed in with a key made on the server instead of name and password.
    private(set) var usesKey: Bool
    private(set) var reach = ServerReach.unknown

    @ObservationIgnored private let keychain = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.subsonic"))
    private static let serverKey = "subsonic.server"
    private static let userKey = "subsonic.user"
    private static let nameKey = "subsonic.name"
    private static let authKey = "subsonic.auth"

    init() {
        let stored = ActiveProfile.defaults.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        server = stored
        user = ActiveProfile.defaults.string(forKey: Self.userKey)
        serverName = ActiveProfile.defaults.string(forKey: Self.nameKey)
        usesKey = ActiveProfile.defaults.string(forKey: Self.authKey) == "apiKey"
        // Saved is saved: whether the secret can be read just now is the check's business, not the setting's.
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
            _ = try await client.ping()
            reach = .reachable
        } catch {
            reach = .failed(error)
        }
    }

    var client: SubsonicClient? {
        guard let server, let secret = keychain.value, !secret.isEmpty else { return nil }
        if usesKey { return SubsonicClient(base: server, apiKey: secret) }
        guard let user else { return nil }
        return SubsonicClient(base: server, user: user, password: secret)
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
        let cleanUser = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.address(address) else { return String(localized: "This address does not look right.") }
        return await keep(url, user: cleanUser, secret: password, client: SubsonicClient(base: url, user: cleanUser, password: password),
                          refused: String(localized: "The server does not accept this name and password."))
    }

    /// Checks a key made on the server, such as a player key in Navidrome, before keeping it.
    func save(server address: String, apiKey: String) async -> String? {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = Self.address(address) else { return String(localized: "This address does not look right.") }
        return await keep(url, user: nil, secret: key, client: SubsonicClient(base: url, apiKey: key),
                          refused: String(localized: "The server does not accept this key."))
    }

    private func keep(_ url: URL, user name: String?, secret: String, client: SubsonicClient, refused: String) async -> String? {
        let type: String?
        do {
            type = try await client.ping()
        } catch MAError.invalidCredentials {
            return refused
        } catch {
            return error.localizedDescription
        }
        ActiveProfile.defaults.set(url.absoluteString, forKey: Self.serverKey)
        ActiveProfile.defaults.set(name, forKey: Self.userKey)
        ActiveProfile.defaults.set(type, forKey: Self.nameKey)
        ActiveProfile.defaults.set(name == nil ? "apiKey" : "password", forKey: Self.authKey)
        keychain.save(secret)
        server = url
        user = name
        serverName = type
        usesKey = name == nil
        isConnected = true
        reach = .reachable
        return nil
    }

    private static func address(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "https://" + trimmed), parts.host != nil else { return nil }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        // Whoever copies the address from the browser often brings the app's own path along.
        if parts.path.hasSuffix("/app") { parts.path.removeLast(4) }
        return parts.url
    }

    func remove() {
        keychain.save("")
        for key in [Self.serverKey, Self.userKey, Self.nameKey, Self.authKey] { ActiveProfile.defaults.removeObject(forKey: key) }
        server = nil
        user = nil
        serverName = nil
        usesKey = false
        isConnected = false
        reach = .unknown
    }
}
