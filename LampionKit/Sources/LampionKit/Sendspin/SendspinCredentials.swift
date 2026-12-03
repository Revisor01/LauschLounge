import CryptoKit
import Foundation

/// The role a pre-shared key plays in a handshake, as named on the wire.
public enum SendspinPSKCategory: String, Sendable, Codable {
    case longTerm = "lt"
    case pairing = "pr"
    case sentinel = "sn"
}

/// Pre-shared keys and their identifiers.
public enum SendspinPSK {
    /// The published key used when no other applies; it authenticates nothing.
    public static let sentinel = Data(SHA256.hash(data: Data("sendspin-sentinel-psk-v1".utf8)))

    /// The identifier a server names a key by in the first handshake message.
    public static func identifier(for psk: Data) -> String {
        SendspinEncoding.base64URL(Data(SHA256.hash(data: Data("sendspin-psk-id-v1".utf8) + psk)))
    }

    /// A new random key.
    public static func generate() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }
}

/// What this device keeps to be recognised by servers: its key pair, its pairing key and one record per paired server.
public struct SendspinCredentials: Codable, Sendable, Equatable {
    /// How many pairings are kept; the specification asks for at least five.
    public static let recordCapacity = 8

    public struct Record: Codable, Sendable, Equatable {
        public let serverId: String
        public let psk: Data
        public var lastUsed: Date

        public init(serverId: String, psk: Data, lastUsed: Date) {
            self.serverId = serverId
            self.psk = psk
            self.lastUsed = lastUsed
        }
    }

    public let privateKey: Data
    public let pairingPSK: Data
    public private(set) var records: [Record]

    public init(privateKey: Data, pairingPSK: Data, records: [Record] = []) {
        self.privateKey = privateKey
        self.pairingPSK = pairingPSK
        self.records = records
    }

    /// Fresh credentials for a device that has none.
    public static func generate() -> SendspinCredentials {
        SendspinCredentials(
            privateKey: Curve25519.KeyAgreement.PrivateKey().rawRepresentation,
            pairingPSK: SendspinPSK.generate()
        )
    }

    /// The raw public key.
    public var publicKey: Data {
        (try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privateKey).publicKey.rawRepresentation) ?? Data()
    }

    /// The identifier servers know this device by: its public key.
    public var clientId: String { SendspinEncoding.base64URL(publicKey) }

    /// The token a server pairs this device with.
    public var pairingToken: SendspinPairingToken? {
        SendspinPairingToken(clientKey: publicKey, pairingPSK: pairingPSK)
    }

    public func record(forServer serverId: String) -> Record? {
        records.first { $0.serverId == serverId }
    }

    /// Stores a pairing, replacing the server's earlier one and evicting the least recently used at capacity.
    public mutating func store(_ record: Record) {
        records.removeAll { $0.serverId == record.serverId }
        if records.count >= Self.recordCapacity, let oldest = records.min(by: { $0.lastUsed < $1.lastUsed }) {
            records.removeAll { $0.serverId == oldest.serverId }
        }
        records.append(record)
    }

    public mutating func removeRecord(forServer serverId: String) {
        records.removeAll { $0.serverId == serverId }
    }

    /// The key a server refers to, or nil when this device does not hold it under that category.
    func resolve(pskId: String, category: SendspinPSKCategory) -> (psk: Data, serverId: String?)? {
        switch category {
        case .sentinel:
            return pskId == SendspinPSK.identifier(for: SendspinPSK.sentinel) ? (SendspinPSK.sentinel, nil) : nil
        case .pairing:
            return pskId == SendspinPSK.identifier(for: pairingPSK) ? (pairingPSK, nil) : nil
        case .longTerm:
            guard let record = records.first(where: { SendspinPSK.identifier(for: $0.psk) == pskId }) else { return nil }
            return (record.psk, record.serverId)
        }
    }
}
