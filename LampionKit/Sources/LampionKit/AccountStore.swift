import Foundation
import Security

/// Shared identifiers of the app, its widget and later the watch.
public enum AppGroup {
    /// The App Group shared by app and extensions.
    public static let identifier = "group.de.godsapp.lampion"

    /// Defaults shared with the extensions.
    public static var defaults: UserDefaults { UserDefaults(suiteName: identifier) ?? .standard }

    /// The shared container directory.
    public static var containerURL: URL {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            ?? FileManager.default.temporaryDirectory
    }
}

/// A signed-in server account.
public struct Account: Codable, Sendable, Equatable {
    public let address: ServerAddress
    public let username: String
    public let serverName: String?

    public init(address: ServerAddress, username: String, serverName: String?) {
        self.address = address
        self.username = username
        self.serverName = serverName
    }
}

/// Stores the account in shared defaults and its token in the shared keychain.
public struct AccountStore: Sendable {
    private let service = "de.godsapp.lampion.token"
    private let accountKey = "account"
    private let selectedPlayerKey = "selectedPlayerId"
    private let accessGroup: String?

    /// Pass the full keychain access group (team prefix included) to share the token with extensions.
    public init(accessGroup: String? = Bundle.main.object(forInfoDictionaryKey: "LampionKeychainGroup") as? String) {
        self.accessGroup = accessGroup
    }

    /// The saved account, if any.
    public var account: Account? {
        guard let data = AppGroup.defaults.data(forKey: accountKey) else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    /// The player the person last chose.
    public var selectedPlayerId: String? {
        get { AppGroup.defaults.string(forKey: selectedPlayerKey) }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: selectedPlayerKey) }
    }

    /// The token of the saved account.
    public func token() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves account and token.
    public func save(_ account: Account, token: String) throws {
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = Data(token.utf8)
        // Widgets and intents run while the device is locked after the first unlock.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw MAError.transport("Keychain \(status)") }
        AppGroup.defaults.set(try JSONEncoder().encode(account), forKey: accountKey)
    }

    /// Removes account, token and the widget state.
    public func signOut() {
        SecItemDelete(baseQuery() as CFDictionary)
        AppGroup.defaults.removeObject(forKey: accountKey)
        AppGroup.defaults.removeObject(forKey: selectedPlayerKey)
        NowPlayingSnapshot.remove()
    }

    /// An HTTP client for the saved account, for widgets and intents.
    public func httpClient() -> MAHTTPClient? {
        guard let account, let token = token() else { return nil }
        return MAHTTPClient(address: account.address, token: token)
    }

    private func baseQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "default"
        ]
        if let accessGroup, !accessGroup.isEmpty, !accessGroup.hasPrefix("$(") {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}
