import Foundation
import Testing
@testable import LampionKit

/// Fixed keys and messages produced with the protocol's reference library.
enum SendspinVectors {
    static let serverStatic = Data(1...32)
    static let serverPublic = hex("07a37cbc142093c8b755dc1b10e86cb426374ad16aa853ed0bdfc0b2b86d1c7c")
    static let clientStatic = Data(101...132)
    static let clientPublic = hex("5714769d116bf76436ae74bc793d2c30ad1903c59ac5273805c7e2698b410c36")
    static let clientId = "VxR2nRFr92Q2rnS8eT0sMK0ZA8WaxSc4BcfiaYtBDDY"
    static let serverEphemeral = Data(41...72)
    static let clientEphemeral = Data(151...182)
    static let pairingPSK = Data(0xe0...0xff)
    static let sentinelId = "GFsV9tLaSQm9HcFWpKsgYQOr7wFTvNUtkmFwuVz3zoo"
    static let prologue = Data(#"{"type":"client/init"}{"type":"server/init"}"#.utf8)
    static let payload1 = Data(#"{"psk_id":"GFsV9tLaSQm9HcFWpKsgYQOr7wFTvNUtkmFwuVz3zoo","psk_category":"sn"}"#.utf8)

    static func hex(_ text: String) -> Data {
        var data = Data()
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            data.append(UInt8(text[index..<next], radix: 16)!)
            index = next
        }
        return data
    }

    struct Suite {
        let suite: NoiseSuite
        let message1: String
        let message2: String
        let handshakeHash: String
        let serverHello: String
        let serverAudio: String
        let clientHello: String
        let clientEmpty: String
    }

    static let chaChaPoly = Suite(
        suite: .chaChaPoly,
        message1: "46b1880a0dca97ae1618d3d8c04cc51b10fd08c1cd8839c1bbf4bd7fe014005d60f8f93cfed3e2fdbeea89d530baba12bc3e677139dbbef68e29e037bd88d3b9426c11b825a5afb2789501e44fa1ddb97f211938a85d8528a7177284ca3d5b4c6e937cd99bf0ba2577d49c6198c671bc41faac4e55d8fbf56b02ef7d",
        message2: "153864612f5c5d47f684d66899a9de4f7c30b5f74a8ebd699642212bce00d938c9af0b74e8699235f1fce39e9933c3c38827",
        handshakeHash: "d9ad1e8e76da91693bdea56a094ff40883ee11df48669a079ecc14e5d828440a",
        serverHello: "f4926ccfaec0c897eb46f11bfd34a2318ad322ce02c68a16760aaef46d5358aa29b945b6c4106da2",
        serverAudio: "6e726d7441907658c520dc4a551b991e6e2dadc6d3a5",
        clientHello: "e1c62011bc27d88dcbaffe9672d298d3c2ae8395222347740f52372937844134f5896d6edae8c9ce",
        clientEmpty: "dc5f96d539c177868ab6e905c41831dd"
    )

    static let aesGCM = Suite(
        suite: .aesGCM,
        message1: "46b1880a0dca97ae1618d3d8c04cc51b10fd08c1cd8839c1bbf4bd7fe014005debc1a099981cfbc98d7e1005083eb0c7c63f8088b9846fa41dfd95bd7a44cb749c4a5db357ccc7cb87595ea32f9ba3c2b1422a54c0f8db36f718f351a8bbac4ff3e3e11ba5c702e129b1d9f58026d960170f71530971b59aad26ebd8",
        message2: "153864612f5c5d47f684d66899a9de4f7c30b5f74a8ebd699642212bce00d93813ff1980b46cc3b083d27aa99cfe2dbdf0f6",
        handshakeHash: "efb9d44f78c4ecd645d53194bc7b6f63a6e30ef4baf7cfa2c35e4b3fc9ff51bd",
        serverHello: "4e3e6f86d2b7afd7b9d04275dd97046a96a3f80903986d302a25d30c0cc24a7b6ed8a0123e0dee9f",
        serverAudio: "59c60d7486ebf842b1011e10c5c31707571289e12e5a",
        clientHello: "fe302623b9553fd2b1b8b123844937885fc0f86af9a0b3b93d5691342ec8af260b041a226c7d6b9e",
        clientEmpty: "994ba09f6782c4e77ccbd3a32696eecb"
    )
}

@Suite("Sendspin: Kodierung und Schlüssel")
struct SendspinEncodingTests {
    @Test func base64URLHasNoPaddingAndUsesTheURLAlphabet() {
        #expect(SendspinEncoding.base64URL(Data([0xfb, 0xff, 0xfe])) == "-__-")
        #expect(SendspinEncoding.base64URL(Data([0x01])) == "AQ")
        #expect(SendspinEncoding.data(base64URL: "-__-") == Data([0xfb, 0xff, 0xfe]))
        #expect(SendspinEncoding.data(base64URL: "AQ") == Data([0x01]))
        #expect(SendspinEncoding.data(base64URL: "AQ==") == Data([0x01]))
        #expect(SendspinEncoding.data(base64URL: "+__-") == nil)
        #expect(SendspinEncoding.data(base64URL: "AQ=") == nil)
    }

    @Test func base32RoundTrip() {
        #expect(SendspinEncoding.base32(Data("foobar".utf8)) == "MZXW6YTBOI")
        #expect(SendspinEncoding.data(base32: "MZXW6YTBOI") == Data("foobar".utf8))
        #expect(SendspinEncoding.data(base32: "MZXW6YT1") == nil)
    }

    @Test func pairingTokenMatchesTheSpecificationExample() throws {
        let token = try #require(SendspinPairingToken(clientKey: Data(0x00...0x1f), pairingPSK: SendspinVectors.pairingPSK))
        #expect(token.text == "SP:0AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQTCQKRMFYYDENBWHA5DYP6BYPC4PSOLZXH5DU6V97M5XXO74HR6LZ7J5PW674PT6X37T6757Y")
        let parsed = try #require(SendspinPairingToken(text: token.text))
        #expect(parsed == token)
    }

    @Test func pairingTokenRejectsWrongInput() {
        #expect(SendspinPairingToken(clientKey: Data(count: 31), pairingPSK: Data(count: 32)) == nil)
        #expect(SendspinPairingToken(text: "SP:1AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQTCQKRMFYYDENBWHA5DYP6BYPC4PSOLZXH5DU6V97M5XXO74HR6LZ7J5PW674PT6X37T6757Y") == nil)
        #expect(SendspinPairingToken(text: "SP:0AAAQ") == nil)
    }

    @Test func keyIdentifiers() {
        #expect(SendspinPSK.sentinel == SendspinVectors.hex("1b5e24dbc1aed95fc2a5a338a90c05df44bd10f5ec1f4cd66cbf86272767b9d3"))
        #expect(SendspinPSK.identifier(for: SendspinPSK.sentinel) == SendspinVectors.sentinelId)
        #expect(SendspinPSK.identifier(for: SendspinVectors.pairingPSK) == "6JvkxqvATBX2x3WV9YLaVi79xjAQxo9YDSmygNm12QY")
        #expect(SendspinPSK.generate().count == 32)
    }

    @Test func clientIdIsThePublicKey() {
        let credentials = SendspinCredentials(privateKey: SendspinVectors.clientStatic, pairingPSK: SendspinVectors.pairingPSK)
        #expect(credentials.publicKey == SendspinVectors.clientPublic)
        #expect(credentials.clientId == SendspinVectors.clientId)
        #expect(credentials.clientId.count == 43)
    }

    @Test func pairingsAreCappedAndTheOldestGoesFirst() {
        var credentials = SendspinCredentials(privateKey: SendspinVectors.clientStatic, pairingPSK: SendspinVectors.pairingPSK)
        for index in 0..<8 {
            credentials.store(.init(serverId: "s\(index)", psk: Data(repeating: UInt8(index), count: 32), lastUsed: Date(timeIntervalSince1970: Double(100 + index))))
        }
        credentials.store(.init(serverId: "s0", psk: Data(repeating: 9, count: 32), lastUsed: Date(timeIntervalSince1970: 200)))
        #expect(credentials.records.count == 8)
        #expect(credentials.record(forServer: "s0")?.psk == Data(repeating: 9, count: 32))
        credentials.store(.init(serverId: "s8", psk: Data(repeating: 8, count: 32), lastUsed: Date(timeIntervalSince1970: 300)))
        #expect(credentials.records.count == 8)
        #expect(credentials.record(forServer: "s1") == nil)
        #expect(credentials.record(forServer: "s2") != nil)
        credentials.removeRecord(forServer: "s8")
        #expect(credentials.records.map(\.serverId) == ["s2", "s3", "s4", "s5", "s6", "s7", "s0"])
    }

    @Test func credentialsResolveKeysByCategory() throws {
        var credentials = SendspinCredentials(privateKey: SendspinVectors.clientStatic, pairingPSK: SendspinVectors.pairingPSK)
        let longTerm = Data(repeating: 5, count: 32)
        credentials.store(.init(serverId: "server", psk: longTerm, lastUsed: Date(timeIntervalSince1970: 1)))
        #expect(credentials.resolve(pskId: SendspinVectors.sentinelId, category: .sentinel)?.psk == SendspinPSK.sentinel)
        #expect(credentials.resolve(pskId: SendspinPSK.identifier(for: SendspinVectors.pairingPSK), category: .pairing)?.psk == SendspinVectors.pairingPSK)
        let resolved = try #require(credentials.resolve(pskId: SendspinPSK.identifier(for: longTerm), category: .longTerm))
        #expect(resolved.psk == longTerm)
        #expect(resolved.serverId == "server")
        #expect(credentials.resolve(pskId: SendspinPSK.identifier(for: longTerm), category: .pairing) == nil)
        #expect(credentials.resolve(pskId: SendspinVectors.sentinelId, category: .longTerm) == nil)
    }

    @Test func credentialsSurviveCoding() throws {
        var credentials = SendspinCredentials(privateKey: SendspinVectors.clientStatic, pairingPSK: SendspinVectors.pairingPSK)
        credentials.store(.init(serverId: "server", psk: Data(repeating: 5, count: 32), lastUsed: Date(timeIntervalSince1970: 1)))
        let decoded = try JSONDecoder().decode(SendspinCredentials.self, from: JSONEncoder().encode(credentials))
        #expect(decoded == credentials)
    }
}

@Suite("Sendspin: Noise KKpsk2")
struct SendspinNoiseTests {
    private func handshake(_ vector: SendspinVectors.Suite) throws -> (server: NoiseTransport, client: NoiseTransport) {
        var server = try NoiseKKpsk2(
            role: .initiator, suite: vector.suite, localStatic: SendspinVectors.serverStatic,
            remoteStatic: SendspinVectors.clientPublic, prologue: SendspinVectors.prologue, ephemeral: SendspinVectors.serverEphemeral
        )
        var client = try NoiseKKpsk2(
            role: .responder, suite: vector.suite, localStatic: SendspinVectors.clientStatic,
            remoteStatic: SendspinVectors.serverPublic, prologue: SendspinVectors.prologue, ephemeral: SendspinVectors.clientEphemeral
        )
        let message1 = try server.writeMessage1(payload: SendspinVectors.payload1)
        #expect(message1 == SendspinVectors.hex(vector.message1))
        #expect(try client.readMessage1(message1) == SendspinVectors.payload1)
        let (message2, clientKeys) = try client.writeMessage2(payload: Data("{}".utf8), psk: SendspinPSK.sentinel)
        #expect(message2 == SendspinVectors.hex(vector.message2))
        let (payload2, serverKeys) = try server.readMessage2(message2, psk: SendspinPSK.sentinel)
        #expect(payload2 == Data("{}".utf8))
        return (serverKeys, clientKeys)
    }

    @Test(arguments: [SendspinVectors.chaChaPoly.suite, SendspinVectors.aesGCM.suite])
    func matchesTheReferenceTranscript(suite: NoiseSuite) throws {
        let vector = suite == .chaChaPoly ? SendspinVectors.chaChaPoly : SendspinVectors.aesGCM
        var (server, client) = try handshake(vector)
        #expect(server.handshakeHash == SendspinVectors.hex(vector.handshakeHash))
        #expect(client.handshakeHash == SendspinVectors.hex(vector.handshakeHash))

        let hello = Data([0]) + Data(#"{"type":"server/hello"}"#.utf8)
        let sealedHello = try server.sending.encrypt(hello)
        #expect(sealedHello == SendspinVectors.hex(vector.serverHello))
        let sealedAudio = try server.sending.encrypt(Data([4]) + Data("hello".utf8))
        #expect(sealedAudio == SendspinVectors.hex(vector.serverAudio))
        #expect(try client.receiving.decrypt(sealedHello) == hello)
        #expect(try client.receiving.decrypt(sealedAudio) == Data([4]) + Data("hello".utf8))

        let clientHello = Data([0]) + Data(#"{"type":"client/hello"}"#.utf8)
        #expect(try client.sending.encrypt(clientHello) == SendspinVectors.hex(vector.clientHello))
        #expect(try client.sending.encrypt(Data()) == SendspinVectors.hex(vector.clientEmpty))
        #expect(try server.receiving.decrypt(SendspinVectors.hex(vector.clientHello)) == clientHello)
        #expect(try server.receiving.decrypt(SendspinVectors.hex(vector.clientEmpty)) == Data())
    }

    @Test func tamperedMessageIsRefusedAndReplayToo() throws {
        let keys = try handshake(SendspinVectors.aesGCM)
        var sender = keys.server.sending
        var receiver = keys.client.receiving
        let sealed = try sender.encrypt(Data("abc".utf8))
        var broken = sealed
        broken[0] ^= 1
        #expect(throws: NoiseError.authenticationFailed) { try receiver.decrypt(broken) }
        #expect(try receiver.decrypt(sealed) == Data("abc".utf8))
        #expect(throws: NoiseError.authenticationFailed) { try receiver.decrypt(sealed) }
        #expect(throws: NoiseError.malformedMessage) { try receiver.decrypt(Data(count: 15)) }
    }

    @Test func wrongKeyFailsTheHandshake() throws {
        var server = try NoiseKKpsk2(
            role: .initiator, suite: .aesGCM, localStatic: SendspinVectors.serverStatic,
            remoteStatic: SendspinVectors.clientPublic, prologue: SendspinVectors.prologue, ephemeral: SendspinVectors.serverEphemeral
        )
        var client = try NoiseKKpsk2(
            role: .responder, suite: .aesGCM, localStatic: SendspinVectors.clientStatic,
            remoteStatic: SendspinVectors.serverPublic, prologue: SendspinVectors.prologue, ephemeral: SendspinVectors.clientEphemeral
        )
        _ = try client.readMessage1(try server.writeMessage1(payload: SendspinVectors.payload1))
        let (message2, _) = try client.writeMessage2(payload: Data("{}".utf8), psk: SendspinVectors.pairingPSK)
        #expect(throws: NoiseError.authenticationFailed) { try server.readMessage2(message2, psk: SendspinPSK.sentinel) }
    }

    @Test func differentPrologueFailsTheFirstMessage() throws {
        var server = try NoiseKKpsk2(
            role: .initiator, suite: .chaChaPoly, localStatic: SendspinVectors.serverStatic,
            remoteStatic: SendspinVectors.clientPublic, prologue: SendspinVectors.prologue
        )
        var client = try NoiseKKpsk2(
            role: .responder, suite: .chaChaPoly, localStatic: SendspinVectors.clientStatic,
            remoteStatic: SendspinVectors.serverPublic, prologue: Data("other".utf8)
        )
        let message1 = try server.writeMessage1(payload: SendspinVectors.payload1)
        #expect(throws: NoiseError.authenticationFailed) { try client.readMessage1(message1) }
    }

    @Test func stepsOutOfOrderAreRefused() throws {
        var client = try NoiseKKpsk2(
            role: .responder, suite: .aesGCM, localStatic: SendspinVectors.clientStatic,
            remoteStatic: SendspinVectors.serverPublic, prologue: Data()
        )
        #expect(throws: NoiseError.outOfOrder) { try client.writeMessage1(payload: Data()) }
        #expect(throws: NoiseError.outOfOrder) { try client.writeMessage2(payload: Data(), psk: SendspinPSK.sentinel) }
        #expect(throws: NoiseError.invalidKey) {
            try NoiseKKpsk2(role: .responder, suite: .aesGCM, localStatic: Data(count: 5), remoteStatic: SendspinVectors.serverPublic, prologue: Data())
        }
    }
}
