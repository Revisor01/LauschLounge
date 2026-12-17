import CryptoKit
import Foundation

/// A code of the parents' own that opens a child's profile, kept only as a salted digest.
public struct ParentPin: Sendable, Equatable {
    public static let lengths = 4...8

    public let salt: Data
    public let digest: Data
    /// Known for codes set since the pad checks each full entry; older ones learn it at the next right entry.
    public let length: Int?

    public init(salt: Data, digest: Data, length: Int? = nil) {
        self.salt = salt
        self.digest = digest
        self.length = length
    }

    /// Four to eight digits.
    public static func isValid(_ pin: String) -> Bool {
        lengths.contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    public static func make(_ pin: String, salt: Data = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })) -> ParentPin? {
        guard isValid(pin) else { return nil }
        return ParentPin(salt: salt, digest: hash(pin, salt: salt), length: pin.count)
    }

    public func matches(_ pin: String) -> Bool {
        Self.isValid(pin) && Self.hash(pin, salt: salt) == digest
    }

    /// The same code with its length, once a right entry shows it.
    public func learning(_ rightEntry: String) -> ParentPin {
        guard length == nil, matches(rightEntry) else { return self }
        return ParentPin(salt: salt, digest: digest, length: rightEntry.count)
    }

    /// The form kept in the keychain.
    public var stored: String {
        let base = "\(salt.base64EncodedString()):\(digest.base64EncodedString())"
        return length.map { "\(base):\($0)" } ?? base
    }

    public init?(stored: String) {
        let parts = stored.split(separator: ":").map(String.init)
        guard parts.count == 2 || parts.count == 3, let salt = Data(base64Encoded: parts[0]), let digest = Data(base64Encoded: parts[1]), !salt.isEmpty, !digest.isEmpty else { return nil }
        var length: Int?
        if parts.count == 3 {
            guard let known = Int(parts[2]), Self.lengths.contains(known) else { return nil }
            length = known
        }
        self.init(salt: salt, digest: digest, length: length)
    }

    private static func hash(_ pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }
}

/// What the pad does after a digit was typed or deleted; every full wrong entry counts, with or without the confirm key.
public enum PinEntry: Sendable, Equatable {
    case wait, accept, reject

    public static func judge(_ typed: String, before: String, pin: ParentPin?) -> PinEntry {
        guard let pin, !typed.isEmpty else { return .wait }
        if pin.matches(typed) { return .accept }
        if let length = pin.length { return typed.count >= length ? .reject : .wait }
        if typed.count >= ParentPin.lengths.upperBound { return .reject }
        // Length unknown: deleting a wrong entry of a possible length is a try as well.
        if typed.count < before.count, before.count >= ParentPin.lengths.lowerBound, !pin.matches(before) { return .reject }
        return .wait
    }
}

/// Wrong codes in a row; after five the pad waits, longer each time, so a child cannot try through all of them.
public struct PinAttempts: Sendable, Equatable, Codable {
    public static let allowed = 5
    public static let pauses: [TimeInterval] = [60, 5 * 60, 15 * 60, 60 * 60]

    public private(set) var failures = 0
    public private(set) var lockedUntil: Date?
    /// Pauses since the last right code, for the length of the next.
    public private(set) var lockouts = 0

    public init() {}

    public func isLocked(at now: Date) -> Bool {
        lockedUntil.map { now < $0 } ?? false
    }

    public mutating func failed(at now: Date) {
        failures += 1
        if failures >= Self.allowed {
            lockedUntil = now.addingTimeInterval(Self.pauses[min(lockouts, Self.pauses.count - 1)])
            lockouts += 1
            failures = 0
        }
    }

    public mutating func succeeded() {
        failures = 0
        lockedUntil = nil
        lockouts = 0
    }

    /// The form kept in the keychain, so closing the app does not end a pause.
    public var stored: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    public init?(stored: String) {
        guard let value = try? JSONDecoder().decode(PinAttempts.self, from: Data(stored.utf8)) else { return nil }
        self = value
    }
}

/// How leaving a child's profile is checked.
public struct UnlockPlan: Sendable, Equatable {
    /// Nothing to check with: no own code and no device code.
    public static let open = UnlockPlan(pin: false, device: false, opens: true)
    /// The device could check but cannot now, and there is no own code.
    public static let refuse = UnlockPlan(pin: false, device: false, opens: false)

    public let pin: Bool
    public let device: Bool
    public let opens: Bool

    public init(pin: Bool, device: Bool, opens: Bool = false) {
        self.pin = pin
        self.device = device
        self.opens = opens
    }

    /// With an own code it is always asked; Face ID, Touch ID or the device code only where allowed.
    public static func make(pinSet: Bool, deviceAllowed: Bool, deviceAvailable: Bool, passcodeSet: Bool) -> UnlockPlan {
        if pinSet { return UnlockPlan(pin: true, device: deviceAllowed && deviceAvailable) }
        switch ProfileRegistry.ownerCheck(available: deviceAvailable, passcodeSet: passcodeSet) {
        case .ask: return UnlockPlan(pin: false, device: true)
        case .skip: return .open
        case .refuse: return .refuse
        }
    }
}
