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
    /// A second address for away from home, such as a reverse proxy or a VPN address.
    public let remoteAddress: ServerAddress?

    public init(address: ServerAddress, username: String, serverName: String?, remoteAddress: ServerAddress? = nil) {
        self.address = address
        self.username = username
        self.serverName = serverName
        self.remoteAddress = remoteAddress
    }

    /// The addresses to try, home first.
    public var addresses: [ServerAddress] {
        [address] + [remoteAddress].compactMap { $0 }.filter { $0 != address }
    }

    public func with(remoteAddress: ServerAddress?) -> Account {
        Account(address: address, username: username, serverName: serverName, remoteAddress: remoteAddress)
    }
}

/// Stores the account in shared defaults and its token in the shared keychain.
public struct AccountStore: Sendable {
    private let service = "de.godsapp.lampion.token"
    private let accountKey = "account"
    private let selectedPlayerKey = "selectedPlayerId"
    private let activeAddressKey = "activeAddress"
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

    /// The address the app reached the server at last; widgets and intents use it too.
    public var activeAddress: ServerAddress? {
        get {
            guard let account, let data = AppGroup.defaults.data(forKey: activeAddressKey),
                  let saved = try? JSONDecoder().decode(ServerAddress.self, from: data) else { return nil }
            return account.addresses.contains(saved) ? saved : nil
        }
        nonmutating set {
            AppGroup.defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: activeAddressKey)
        }
    }

    /// Replaces the saved account and keeps the token.
    public func update(_ account: Account) throws {
        AppGroup.defaults.set(try JSONEncoder().encode(account), forKey: accountKey)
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
        AppGroup.defaults.removeObject(forKey: activeAddressKey)
        NowPlayingSnapshot.remove()
    }

    /// An HTTP client for the saved account, for widgets and intents.
    public func httpClient() -> MAHTTPClient? {
        guard let account, let token = token() else { return nil }
        return MAHTTPClient(address: activeAddress ?? account.address, token: token)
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
