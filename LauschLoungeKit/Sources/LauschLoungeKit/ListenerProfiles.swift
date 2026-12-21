import Foundation

/// Someone who listens on this device: the owner, another person, or a child whose profile is locked.
public struct ListenerProfile: Codable, Sendable, Hashable, Identifiable {
    public static let mainId = "main"

    public let id: String
    public var name: String
    public var isChild: Bool

    public init(id: String, name: String, isChild: Bool) {
        self.id = id
        self.name = name
        self.isChild = isChild
    }

    public var isMain: Bool { id == Self.mainId }
}

/// The profiles of this device and which one is listening now.
public struct ProfileRegistry: Codable, Sendable, Equatable {
    public private(set) var profiles: [ListenerProfile]
    public private(set) var activeId: String

    public init(ownerName: String = "") {
        profiles = [ListenerProfile(id: ListenerProfile.mainId, name: ownerName, isChild: false)]
        activeId = ListenerProfile.mainId
    }

    public var active: ListenerProfile { profiles.first { $0.id == activeId } ?? profiles[0] }
    /// Everyone besides the owner.
    public var others: [ListenerProfile] { profiles.filter { !$0.isMain } }

    public func profile(_ id: String) -> ListenerProfile? { profiles.first { $0.id == id } }

    @discardableResult
    public mutating func add(named name: String, isChild: Bool, id: String = UUID().uuidString) -> ListenerProfile {
        let profile = ListenerProfile(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), isChild: isChild)
        profiles.append(profile)
        return profile
    }

    public mutating func rename(_ id: String, to name: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The owner's profile is never a child's.
    public mutating func setChild(_ id: String, _ isChild: Bool) {
        guard id != ListenerProfile.mainId, let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].isChild = isChild
    }

    /// The owner's profile stays; removing the one listening now goes back to the owner.
    @discardableResult
    public mutating func remove(_ id: String) -> Bool {
        guard id != ListenerProfile.mainId, profiles.contains(where: { $0.id == id }) else { return false }
        profiles.removeAll { $0.id == id }
        if activeId == id { activeId = ListenerProfile.mainId }
        return true
    }

    public mutating func activate(_ id: String) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeId = id
    }

    public enum OwnerCheck: Sendable, Equatable { case ask, skip, refuse }

    /// Without a device code nobody can be checked, so the profile opens rather than locking everyone in.
    public static func ownerCheck(available: Bool, passcodeSet: Bool) -> OwnerCheck {
        if available { return .ask }
        return passcodeSet ? .refuse : .skip
    }

    /// A child's profile is only left after the device owner proves who they are.
    public func needsUnlock(toActivate id: String) -> Bool {
        active.isChild && id != activeId
    }

    public var offersCarSwitch: Bool { profiles.count > 1 }

    /// Every profile as the car lists it; the car cannot ask for the parents' code, so a child's profile stays shut there.
    public var carChoices: [CarProfileChoice] {
        profiles.map { profile in
            let state: CarProfileChoice.State = profile.id == activeId ? .current : needsUnlock(toActivate: profile.id) ? .locked : .open
            return CarProfileChoice(profile: profile, state: state)
        }
    }

    /// Switches only where no unlock is needed; false leaves the profile as it was.
    @discardableResult
    public mutating func activateInCar(_ id: String) -> Bool {
        guard carChoices.first(where: { $0.profile.id == id })?.state == .open else { return false }
        activate(id)
        return true
    }
}

/// A profile in the car's list, with whether it can be chosen there.
public struct CarProfileChoice: Sendable, Equatable {
    public enum State: Sendable, Equatable { case current, open, locked }

    public let profile: ListenerProfile
    public let state: State
}

/// Where a profile keeps its settings, accounts and files; the owner's stay where they always were.
public enum ProfileScope {
    public static func defaultsSuite(for id: String) -> String? {
        id == ListenerProfile.mainId ? nil : "de.godsapp.lampion.profile.\(id)"
    }

    public static func service(_ base: String, for id: String) -> String {
        id == ListenerProfile.mainId ? base : "\(base).profile.\(id)"
    }

    public static func folder(_ base: URL, for id: String) -> URL {
        id == ListenerProfile.mainId ? base : base.appending(path: "Profiles/\(id)", directoryHint: .isDirectory)
    }
}
