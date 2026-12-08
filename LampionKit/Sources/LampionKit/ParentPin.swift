import CryptoKit
import Foundation

/// A code of the parents' own that opens a child's profile, kept only as a salted digest.
public struct ParentPin: Sendable, Equatable {
    public static let lengths = 4...8

    public let salt: Data
    public let digest: Data

    public init(salt: Data, digest: Data) {
        self.salt = salt
        self.digest = digest
    }

    /// Four to eight digits.
    public static func isValid(_ pin: String) -> Bool {
        lengths.contains(pin.count) && pin.allSatisfy { $0.isASCII && $0.isNumber }
    }

    public static func make(_ pin: String, salt: Data = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })) -> ParentPin? {
        guard isValid(pin) else { return nil }
        return ParentPin(salt: salt, digest: hash(pin, salt: salt))
    }

    public func matches(_ pin: String) -> Bool {
        Self.isValid(pin) && Self.hash(pin, salt: salt) == digest
    }

    /// The form kept in the keychain.
    public var stored: String { "\(salt.base64EncodedString()):\(digest.base64EncodedString())" }

    public init?(stored: String) {
        let parts = stored.split(separator: ":").map(String.init)
        guard parts.count == 2, let salt = Data(base64Encoded: parts[0]), let digest = Data(base64Encoded: parts[1]), !salt.isEmpty, !digest.isEmpty else { return nil }
        self.init(salt: salt, digest: digest)
    }

    private static func hash(_ pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }
}

/// Wrong codes in a row; after five the pad waits a minute, so a child cannot try through all of them.
public struct PinAttempts: Sendable, Equatable {
    public static let allowed = 5
    public static let pause: TimeInterval = 60

    public private(set) var failures = 0
    public private(set) var lockedUntil: Date?

    public init() {}

    public func isLocked(at now: Date) -> Bool {
        lockedUntil.map { now < $0 } ?? false
    }

    public mutating func failed(at now: Date) {
        failures += 1
        if failures >= Self.allowed {
            lockedUntil = now.addingTimeInterval(Self.pause)
            failures = 0
        }
    }

    public mutating func succeeded() {
        failures = 0
        lockedUntil = nil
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
