import CryptoKit
import Foundation

/// Errors of the Noise layer; each one ends the connection without a reply.
public enum NoiseError: Error, Equatable {
    case invalidKey
    case malformedMessage
    case authenticationFailed
    case outOfOrder
    case messageTooLarge
}

/// The cipher suites Sendspin defines for its Noise handshake.
public enum NoiseSuite: String, Sendable, Codable, CaseIterable {
    case chaChaPoly = "25519_ChaChaPoly_SHA256"
    case aesGCM = "25519_AESGCM_SHA256"

    var protocolName: String { "Noise_KKpsk2_\(rawValue)" }

    func nonce(_ counter: UInt64) -> Data {
        var nonce = Data(count: 4)
        let bytes = self == .chaChaPoly ? counter.littleEndian : counter.bigEndian
        withUnsafeBytes(of: bytes) { nonce.append(contentsOf: $0) }
        return nonce
    }

    func seal(_ plaintext: Data, key: SymmetricKey, counter: UInt64, authenticating ad: Data) throws -> Data {
        switch self {
        case .chaChaPoly:
            let box = try ChaChaPoly.seal(plaintext, using: key, nonce: ChaChaPoly.Nonce(data: nonce(counter)), authenticating: ad)
            return joined(box.ciphertext, box.tag)
        case .aesGCM:
            let box = try AES.GCM.seal(plaintext, using: key, nonce: AES.GCM.Nonce(data: nonce(counter)), authenticating: ad)
            return joined(box.ciphertext, box.tag)
        }
    }

    /// A fresh buffer, since the parts are slices whose indices do not start at zero.
    private func joined(_ ciphertext: Data, _ tag: Data) -> Data {
        var message = Data(capacity: ciphertext.count + tag.count)
        message.append(ciphertext)
        message.append(tag)
        return message
    }

    func open(_ message: Data, key: SymmetricKey, counter: UInt64, authenticating ad: Data) throws -> Data {
        guard message.count >= 16 else { throw NoiseError.malformedMessage }
        let ciphertext = message.dropLast(16)
        let tag = message.suffix(16)
        do {
            switch self {
            case .chaChaPoly:
                let box = try ChaChaPoly.SealedBox(nonce: ChaChaPoly.Nonce(data: nonce(counter)), ciphertext: ciphertext, tag: tag)
                return try ChaChaPoly.open(box, using: key, authenticating: ad)
            case .aesGCM:
                let box = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonce(counter)), ciphertext: ciphertext, tag: tag)
                return try AES.GCM.open(box, using: key, authenticating: ad)
            }
        } catch {
            throw NoiseError.authenticationFailed
        }
    }
}

/// One direction of an encrypted Noise channel.
public struct NoiseCipherState: Sendable {
    let suite: NoiseSuite
    private(set) var key: SymmetricKey?
    private(set) var counter: UInt64 = 0

    init(suite: NoiseSuite, key: SymmetricKey? = nil) {
        self.suite = suite
        self.key = key
    }

    mutating func setKey(_ data: Data) {
        key = SymmetricKey(data: data)
        counter = 0
    }

    /// Encrypts one message and advances the counter.
    public mutating func encrypt(_ plaintext: Data, authenticating ad: Data = Data()) throws -> Data {
        guard let key else { return plaintext }
        let sealed = try suite.seal(plaintext, key: key, counter: counter, authenticating: ad)
        counter += 1
        return sealed
    }

    /// Decrypts one message; the counter only advances when it authenticates.
    public mutating func decrypt(_ message: Data, authenticating ad: Data = Data()) throws -> Data {
        guard let key else { return message }
        let plaintext = try suite.open(message, key: key, counter: counter, authenticating: ad)
        counter += 1
        return plaintext
    }
}

/// The hash chain and chaining key of a Noise handshake.
struct NoiseSymmetricState: Sendable {
    private(set) var chainingKey: Data
    private(set) var hash: Data
    var cipher: NoiseCipherState

    init(suite: NoiseSuite) {
        let name = Data(suite.protocolName.utf8)
        // Names longer than the hash are hashed, shorter ones zero-padded.
        hash = name.count <= 32 ? name + Data(count: 32 - name.count) : Data(SHA256.hash(data: name))
        chainingKey = hash
        cipher = NoiseCipherState(suite: suite)
    }

    mutating func mixHash(_ data: Data) {
        hash = Data(SHA256.hash(data: hash + data))
    }

    mutating func mixKey(_ material: Data) {
        let outputs = Self.hkdf(chainingKey: chainingKey, material: material, count: 2)
        chainingKey = outputs[0]
        cipher.setKey(outputs[1])
    }

    mutating func mixKeyAndHash(_ material: Data) {
        let outputs = Self.hkdf(chainingKey: chainingKey, material: material, count: 3)
        chainingKey = outputs[0]
        mixHash(outputs[1])
        cipher.setKey(outputs[2])
    }

    mutating func encryptAndHash(_ plaintext: Data) throws -> Data {
        let ciphertext = try cipher.encrypt(plaintext, authenticating: hash)
        mixHash(ciphertext)
        return ciphertext
    }

    mutating func decryptAndHash(_ ciphertext: Data) throws -> Data {
        let plaintext = try cipher.decrypt(ciphertext, authenticating: hash)
        mixHash(ciphertext)
        return plaintext
    }

    func split() -> (first: NoiseCipherState, second: NoiseCipherState) {
        let outputs = Self.hkdf(chainingKey: chainingKey, material: Data(), count: 2)
        return (
            NoiseCipherState(suite: cipher.suite, key: SymmetricKey(data: outputs[0])),
            NoiseCipherState(suite: cipher.suite, key: SymmetricKey(data: outputs[1]))
        )
    }

    /// The HKDF of the Noise specification, which chains HMAC outputs instead of using an info field.
    static func hkdf(chainingKey: Data, material: Data, count: Int) -> [Data] {
        let tempKey = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: material, using: SymmetricKey(data: chainingKey))))
        var outputs: [Data] = []
        var previous = Data()
        for index in 1...count {
            previous = Data(HMAC<SHA256>.authenticationCode(for: previous + [UInt8(index)], using: tempKey))
            outputs.append(previous)
        }
        return outputs
    }
}

/// The two cipher states after a handshake, seen from one side, and the handshake hash.
public struct NoiseTransport: Sendable {
    public var sending: NoiseCipherState
    public var receiving: NoiseCipherState
    /// Binds a later re-handshake to this one.
    public let handshakeHash: Data
}

/// A Noise `KKpsk2` handshake: both static keys are known up front, the PSK enters with the second message.
public struct NoiseKKpsk2: Sendable {
    public enum Role: Sendable { case initiator, responder }

    private let role: Role
    private var symmetric: NoiseSymmetricState
    private let localStatic: Curve25519.KeyAgreement.PrivateKey
    private let remoteStatic: Curve25519.KeyAgreement.PublicKey
    private var localEphemeral: Curve25519.KeyAgreement.PrivateKey
    private var remoteEphemeral: Curve25519.KeyAgreement.PublicKey?
    private var step = 0

    /// `ephemeral` is only passed by tests that need a fixed transcript.
    public init(
        role: Role, suite: NoiseSuite, localStatic: Data, remoteStatic: Data, prologue: Data, ephemeral: Data? = nil
    ) throws {
        guard let local = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: localStatic),
              let remote = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: remoteStatic) else {
            throw NoiseError.invalidKey
        }
        self.role = role
        self.localStatic = local
        self.remoteStatic = remote
        if let ephemeral {
            guard let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: ephemeral) else { throw NoiseError.invalidKey }
            localEphemeral = key
        } else {
            localEphemeral = Curve25519.KeyAgreement.PrivateKey()
        }
        symmetric = NoiseSymmetricState(suite: suite)
        symmetric.mixHash(prologue)
        let initiatorStatic = role == .initiator ? local.publicKey.rawRepresentation : remoteStatic
        let responderStatic = role == .initiator ? remoteStatic : local.publicKey.rawRepresentation
        symmetric.mixHash(initiatorStatic)
        symmetric.mixHash(responderStatic)
    }

    private func dh(_ secret: Curve25519.KeyAgreement.PrivateKey, _ peer: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        guard let shared = try? secret.sharedSecretFromKeyAgreement(with: peer) else { throw NoiseError.invalidKey }
        return shared.withUnsafeBytes { Data($0) }
    }

    /// Initiator: writes message 1 (`e, es, ss`) around the payload.
    public mutating func writeMessage1(payload: Data) throws -> Data {
        guard role == .initiator, step == 0 else { throw NoiseError.outOfOrder }
        let ephemeral = localEphemeral.publicKey.rawRepresentation
        symmetric.mixHash(ephemeral)
        symmetric.mixKey(ephemeral)
        symmetric.mixKey(try dh(localEphemeral, remoteStatic))
        symmetric.mixKey(try dh(localStatic, remoteStatic))
        step = 1
        return ephemeral + (try symmetric.encryptAndHash(payload))
    }

    /// Responder: reads message 1; its payload is readable before the PSK is known.
    public mutating func readMessage1(_ message: Data) throws -> Data {
        guard role == .responder, step == 0 else { throw NoiseError.outOfOrder }
        guard message.count >= 32 + 16,
              let ephemeral = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: message.prefix(32)) else {
            throw NoiseError.malformedMessage
        }
        var next = symmetric
        next.mixHash(ephemeral.rawRepresentation)
        next.mixKey(ephemeral.rawRepresentation)
        next.mixKey(try dh(localStatic, ephemeral))
        next.mixKey(try dh(localStatic, remoteStatic))
        let payload = try next.decryptAndHash(Data(message.dropFirst(32)))
        symmetric = next
        remoteEphemeral = ephemeral
        step = 1
        return payload
    }

    /// Responder: writes message 2 (`e, ee, se, psk`) and returns the transport keys.
    public mutating func writeMessage2(payload: Data, psk: Data) throws -> (message: Data, transport: NoiseTransport) {
        guard role == .responder, step == 1, let remoteEphemeral else { throw NoiseError.outOfOrder }
        guard psk.count == 32 else { throw NoiseError.invalidKey }
        let ephemeral = localEphemeral.publicKey.rawRepresentation
        symmetric.mixHash(ephemeral)
        symmetric.mixKey(ephemeral)
        symmetric.mixKey(try dh(localEphemeral, remoteEphemeral))
        symmetric.mixKey(try dh(localEphemeral, remoteStatic))
        symmetric.mixKeyAndHash(psk)
        let message = ephemeral + (try symmetric.encryptAndHash(payload))
        step = 2
        let keys = symmetric.split()
        return (message, NoiseTransport(sending: keys.second, receiving: keys.first, handshakeHash: symmetric.hash))
    }

    /// Initiator: reads message 2 under the given PSK and returns the payload and the transport keys.
    public mutating func readMessage2(_ message: Data, psk: Data) throws -> (payload: Data, transport: NoiseTransport) {
        guard role == .initiator, step == 1 else { throw NoiseError.outOfOrder }
        guard psk.count == 32 else { throw NoiseError.invalidKey }
        guard message.count >= 32 + 16,
              let ephemeral = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: message.prefix(32)) else {
            throw NoiseError.malformedMessage
        }
        var next = symmetric
        next.mixHash(ephemeral.rawRepresentation)
        next.mixKey(ephemeral.rawRepresentation)
        next.mixKey(try dh(localEphemeral, ephemeral))
        next.mixKey(try dh(localStatic, ephemeral))
        next.mixKeyAndHash(psk)
        let payload = try next.decryptAndHash(Data(message.dropFirst(32)))
        symmetric = next
        step = 2
        let keys = next.split()
        return (payload, NoiseTransport(sending: keys.first, receiving: keys.second, handshakeHash: next.hash))
    }
}
