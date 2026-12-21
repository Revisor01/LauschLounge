import Foundation
import Observation
import LauschLoungeKit

/// The places of the profile listening now; every store reads its settings, accounts and files through here.
enum ActiveProfile {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var id = ListenerProfile.mainId
        var defaults = UserDefaults.standard
    }

    private static let box = Box()

    static var id: String {
        box.lock.withLock { box.id }
    }

    static var defaults: UserDefaults {
        box.lock.withLock { box.defaults }
    }

    /// Only the profile session sets it, before it builds the model of the new profile.
    static func set(_ id: String) {
        let defaults = ProfileScope.defaultsSuite(for: id).flatMap(UserDefaults.init(suiteName:)) ?? .standard
        box.lock.withLock {
            box.id = id
            box.defaults = defaults
        }
        for folder in [support, caches] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    static var support: URL { ProfileScope.folder(.applicationSupportDirectory, for: id) }
    static var caches: URL { ProfileScope.folder(.cachesDirectory, for: id) }

    static func service(_ base: String) -> String { ProfileScope.service(base, for: id) }
}

/// Which profile listens on this device; switching builds a fresh model with that profile's places.
@MainActor
@Observable
final class ProfileSession {
    static let shared = ProfileSession()

    private(set) var registry: ProfileRegistry
    private(set) var model: AppModel

    private static let registryKey = "profiles.v1"
    /// Every account a profile can hold, so removing the profile leaves none behind.
    static let keychainServices = [
        "de.godsapp.lampion.plex", "de.godsapp.lampion.plex.server", "de.godsapp.lampion.audiobookshelf",
        "de.godsapp.lampion.subsonic", "de.godsapp.lampion.jellyfin", "de.godsapp.lampion.lastfm", "de.godsapp.lampion.listenbrainz",
    ]

    private init() {
        let stored = UserDefaults.standard.data(forKey: Self.registryKey).flatMap { try? JSONDecoder().decode(ProfileRegistry.self, from: $0) }
        let registry = stored ?? ProfileRegistry()
        self.registry = registry
        ActiveProfile.set(registry.activeId)
        model = AppModel(profile: registry.active)
    }

    var active: ListenerProfile { registry.active }

    /// Leaving a child's profile asks for Face ID or the device code first; false when that was refused.
    @discardableResult
    func activate(_ id: String) async -> Bool {
        guard id != registry.activeId, registry.profile(id) != nil else { return false }
        if registry.needsUnlock(toActivate: id), !model.parentUnlocked {
            guard await Self.ownerConfirms(String(localized: "Leave the children's profile")) else { return false }
        }
        switchTo(id)
        return true
    }

    /// The car cannot ask for the parents' code, so it switches only where none is needed.
    @discardableResult
    func activateInCar(_ id: String) -> Bool {
        var trial = registry
        guard trial.activateInCar(id) else { return false }
        switchTo(id)
        return true
    }

    private func switchTo(_ id: String) {
        model.shutDown()
        registry.activate(id)
        save()
        ActiveProfile.set(id)
        model = AppModel(profile: registry.active)
    }

    @discardableResult
    func add(named name: String, isChild: Bool) -> ListenerProfile {
        let profile = registry.add(named: name, isChild: isChild)
        save()
        // A new profile starts without the welcome; its sources are added in the settings.
        ProfileScope.defaultsSuite(for: profile.id).flatMap(UserDefaults.init(suiteName:))?.set(true, forKey: "setup.done")
        return profile
    }

    func setChild(_ id: String, _ isChild: Bool) {
        registry.setChild(id, isChild)
        save()
    }

    func rename(_ id: String, to name: String) {
        registry.rename(id, to: name)
        save()
    }

    /// Takes away the profile with its accounts, settings and files; only from the owner's profile.
    func remove(_ id: String) {
        guard registry.active.isMain, registry.remove(id) else { return }
        save()
        for service in Self.keychainServices {
            KeychainItem(service: ProfileScope.service(service, for: id)).save("")
        }
        if let suite = ProfileScope.defaultsSuite(for: id) {
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        for base in [URL.applicationSupportDirectory, URL.cachesDirectory] {
            try? FileManager.default.removeItem(at: ProfileScope.folder(base, for: id))
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(registry), forKey: Self.registryKey)
    }

    /// The parents' own code, Face ID, Touch ID or the device code; the parents know them, the children do not.
    static func ownerConfirms(_ reason: String) async -> Bool {
        await ParentLock.shared.confirm(reason)
    }
}
