import Foundation
import Security
import LampionKit

/// Keeps what makes this iPhone a known player: its key pair and pairings in the keychain, its settings in the defaults.
struct LocalPlayerStore {
    private let service = "de.godsapp.lampion.sendspin"
    private let fallbackKey = "localPlayerCredentials"
    private let idKey = "localPlayerId"
    private let volumeKey = "localPlayerVolume"
    private let mutedKey = "localPlayerMuted"
    private let preferredKey = "localPlayerPreferred"

    /// The player's identifier, readable without the keychain.
    var playerId: String? { AppGroup.defaults.string(forKey: idKey) }

    var volume: Int {
        get { AppGroup.defaults.object(forKey: volumeKey) as? Int ?? 100 }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: volumeKey) }
    }

    var muted: Bool {
        get { AppGroup.defaults.bool(forKey: mutedKey) }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: mutedKey) }
    }

    /// Whether this device is the person's chosen speaker; nil until the first launch decided.
    var prefersLocal: Bool? {
        get { AppGroup.defaults.object(forKey: preferredKey) as? Bool }
        nonmutating set { AppGroup.defaults.set(newValue, forKey: preferredKey) }
    }

    /// The saved credentials, or new ones on first use.
    func credentials() -> SendspinCredentials {
        if let data = read() ?? AppGroup.defaults.data(forKey: fallbackKey),
           let saved = try? JSONDecoder().decode(SendspinCredentials.self, from: data) {
            AppGroup.defaults.set(saved.clientId, forKey: idKey)
            return saved
        }
        let fresh = SendspinCredentials.generate()
        save(fresh)
        return fresh
    }

    func save(_ credentials: SendspinCredentials) {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        AppGroup.defaults.set(credentials.clientId, forKey: idKey)
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = data
        // Playback reconnects while the phone is locked.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(item as CFDictionary, nil) == errSecSuccess {
            AppGroup.defaults.removeObject(forKey: fallbackKey)
        } else {
            // Without a keychain the identity would change on every launch and litter the server with players.
            AppGroup.defaults.set(data, forKey: fallbackKey)
        }
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "default"
        ]
    }

    private func read() -> Data? {
        var item = query
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }
}
