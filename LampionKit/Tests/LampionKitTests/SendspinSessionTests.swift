import Foundation
import Testing
@testable import LampionKit

/// A settable clock for the session under test.
final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int64

    init(_ value: Int64) { self.value = value }

    var now: Int64 {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// The server side of a Sendspin connection, enough to drive a session through its states.
struct ScriptedServer {
    static let id = SendspinEncoding.base64URL(SendspinVectors.serverPublic)
    static let initMessage = Data(#"{"type":"server/init","payload":{"server_id":"\#(id)","version":1}}"#.utf8)

    var transport: NoiseTransport?
    private var noise: NoiseKKpsk2?

    /// Noise message 1 for the first handshake, as the cleartext frame that carries it.
    mutating func handshake(clientInit: Data, pskId: String, category: String, suite: NoiseSuite = .aesGCM) throws -> Data {
        var noise = try NoiseKKpsk2(
            role: .initiator, suite: suite, localStatic: SendspinVectors.serverStatic,
            remoteStatic: SendspinVectors.clientPublic, prologue: clientInit + Self.initMessage,
            ephemeral: SendspinVectors.serverEphemeral
        )
        let message = try noise.writeMessage1(payload: Data(#"{"psk_id":"\#(pskId)","psk_category":"\#(category)"}"#.utf8))
        self.noise = noise
        return Data(#"{"type":"noise/handshake","payload":{"data":"\#(SendspinEncoding.base64URL(message))"}}"#.utf8)
    }

    /// Takes the client's cleartext reply and derives the transport keys.
    mutating func finish(reply: Data, psk: Data) throws {
        struct Frame: Decodable {
            struct Payload: Decodable { let data: String }
            let type: String
            let payload: Payload
        }
        let frame = try JSONDecoder().decode(Frame.self, from: reply)
        #expect(frame.type == "noise/handshake")
        let message = try #require(SendspinEncoding.data(base64URL: frame.payload.data))
        guard var noise else { throw NoiseError.outOfOrder }
        transport = try noise.readMessage2(message, psk: psk).transport
        self.noise = nil
    }

    mutating func seal(_ json: String) throws -> Data {
        try seal(type: 0, body: Data(json.utf8))
    }

    mutating func seal(type: UInt8, body: Data) throws -> Data {
        guard var keys = transport else { throw NoiseError.outOfOrder }
        defer { transport = keys }
        return try keys.sending.encrypt(Data([type]) + body)
    }

    /// Reads past messages a test does not look at, so the receive counter stays in step.
    mutating func absorb(_ outputs: [SendspinSession.Output]) throws {
        guard var keys = transport else { throw NoiseError.outOfOrder }
        for case .sendBinary(let data) in outputs { _ = try keys.receiving.decrypt(data) }
        transport = keys
    }

    /// Decrypts a message from the client and returns its JSON text.
    mutating func open(_ output: SendspinSession.Output?) throws -> String {
        guard case .sendBinary(let data)? = output, var keys = transport else { throw NoiseError.malformedMessage }
        defer { transport = keys }
        let plaintext = try keys.receiving.decrypt(data)
        #expect(plaintext.first == 0)
        return String(decoding: plaintext.dropFirst(), as: UTF8.self)
    }
}

@Suite("Sendspin: Sitzung")
struct SendspinSessionTests {
    private let clock = ManualClock(1_000_000)
    private let day = Date(timeIntervalSince1970: 1_800_000_000)
    private let longTerm = Data(repeating: 7, count: 32)

    private func session(
        proxyToken: String? = nil, unpairedAccess: Bool = true, records: [SendspinCredentials.Record] = []
    ) -> SendspinSession {
        let clock = clock
        let day = day
        let longTerm = longTerm
        return SendspinSession(
            configuration: .init(
                name: "Wohnzimmer",
                deviceInfo: SendspinDeviceInfo(productName: "Mobile Application", manufacturer: "Apple", softwareVersion: "1.0"),
                proxyToken: proxyToken, unpairedAccess: unpairedAccess
            ),
            credentials: SendspinCredentials(privateKey: SendspinVectors.clientStatic, pairingPSK: SendspinVectors.pairingPSK, records: records),
            now: { clock.now }, date: { day }, random: { longTerm }, ephemeral: SendspinVectors.clientEphemeral
        )
    }

    private func text(_ output: SendspinSession.Output?) -> String? {
        guard case .sendText(let data)? = output else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Runs the cleartext part and the handshake; leaves the session waiting for `server/hello`.
    private func secure(
        _ session: inout SendspinSession, _ server: inout ScriptedServer, pskId: String = SendspinVectors.sentinelId,
        category: String = "sn", psk: Data = SendspinPSK.sentinel
    ) throws -> [SendspinSession.Output] {
        let start = session.start()
        guard case .sendText(let clientInit)? = start.first else { throw NoiseError.malformedMessage }
        #expect(session.receive(text: ScriptedServer.initMessage) == [])
        let outputs = session.receive(text: try server.handshake(clientInit: clientInit, pskId: pskId, category: category))
        guard case .sendText(let reply)? = outputs.first else { throw NoiseError.malformedMessage }
        try server.finish(reply: reply, psk: psk)
        return Array(outputs.dropFirst())
    }

    /// Brings a session to the active state with the player role.
    private func activate(_ session: inout SendspinSession, _ server: inout ScriptedServer) throws {
        _ = try secure(&session, &server)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        try server.absorb(session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["playback"],"active_roles":["player@v1"]}}"#),
            at: clock.now
        ))
    }

    /// Answers a full burst of clock requests; the first exchange has the shortest round trip.
    private func synchronise(_ session: inout SendspinSession, _ server: inout ScriptedServer) throws -> [SendspinSession.Output] {
        var outputs = session.tick()
        for round in 0..<8 {
            let sent = clock.now
            #expect(try server.open(outputs.first) == #"{"payload":{"client_transmitted":\#(sent)},"type":"client/time"}"#)
            let received = sent + 100 + Int64(round) * 10
            clock.now = received
            let reply = #"{"type":"server/time","payload":{"client_transmitted":\#(sent),"server_received":\#(sent + 5_000_040),"server_transmitted":\#(sent + 5_000_050)}}"#
            outputs = session.receive(binary: try server.seal(reply), at: received)
        }
        return outputs
    }

    @Test func handshakeHelloAndActivation() throws {
        var session = session()
        var server = ScriptedServer()
        #expect(text(session.start().first) == #"{"payload":{"client_id":"VxR2nRFr92Q2rnS8eT0sMK0ZA8WaxSc4BcfiaYtBDDY","suite":"25519_AESGCM_SHA256","version":1},"type":"client/init"}"#)

        var fresh = self.session()
        let events = try secure(&fresh, &server)
        #expect(events == [.event(.secured(serverId: ScriptedServer.id, paired: false))])
        #expect(fresh.serverId == ScriptedServer.id)
        #expect(fresh.isPaired == false)

        let hello = fresh.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now)
        #expect(hello.count == 2)
        #expect(try server.open(hello.first) == #"{"payload":{"device_info":{"manufacturer":"Apple","product_name":"Mobile Application","software_version":"1.0"},"name":"Wohnzimmer","player@v1_support":{"buffer_capacity":1200000,"supported_formats":[{"bit_depth":16,"channels":2,"codec":"pcm","sample_rate":48000}]},"supported_pair_methods":{"pairing_psk":{}},"supported_roles":["player@v1"],"unpaired_access":{"enabled":true}},"type":"client/hello"}"#)
        #expect(hello.last == .event(.serverName("Server")))

        let activated = fresh.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["playback"],"active_roles":["player@v1"]}}"#),
            at: clock.now
        )
        // The first state has to wait for the clock.
        #expect(activated == [.event(.activated(playerActive: true, playback: true))])
        #expect(fresh.isPlayerActive)
    }

    @Test func clockBurstFeedsTheBestSampleAndReleasesTheState() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        let outputs = try synchronise(&session, &server)
        #expect(outputs.count == 2)
        #expect(outputs.first == .event(.clock(SendspinClockMapping(offset: 4_999_995, drift: 0, lastUpdate: 1_000_100))))
        #expect(try server.open(outputs.last) == #"{"payload":{"available":true,"player":{"min_buffer_ms":300,"muted":false,"output_delay_ms":0,"required_lead_time_ms":500,"supported_commands":["volume","mute"],"volume":100}},"type":"client/state"}"#)
        #expect(session.timeFilter.count == 1)
        // The next burst waits for its interval.
        #expect(session.tick() == [])
        clock.now += 300_000
        #expect(session.tick().count == 1)
    }

    @Test func lateClockReplyAbandonsTheBurst() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        let sent = clock.now
        #expect(session.tick().count == 1)
        clock.now = sent + 1_000_001
        #expect(session.tick() == [])
        let reply = #"{"type":"server/time","payload":{"client_transmitted":\#(sent),"server_received":1,"server_transmitted":2}}"#
        #expect(session.receive(binary: try server.seal(reply), at: clock.now) == [])
        #expect(session.timeFilter.count == 0)
        clock.now += 300_000
        #expect(session.tick().count == 1)
    }

    @Test func volumeAndMuteCommandsAreAppliedAndReported() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        try server.absorb(try synchronise(&session, &server))
        let volume = session.receive(
            binary: try server.seal(#"{"type":"server/command","payload":{"player":{"command":"volume","volume":40}}}"#), at: clock.now
        )
        #expect(volume.first == .event(.volume(40)))
        #expect(try server.open(volume.last) == #"{"payload":{"available":true,"player":{"min_buffer_ms":300,"muted":false,"output_delay_ms":0,"required_lead_time_ms":500,"supported_commands":["volume","mute"],"volume":40}},"type":"client/state"}"#)
        let mute = session.receive(
            binary: try server.seal(#"{"type":"server/command","payload":{"player":{"command":"mute","mute":true}}}"#), at: clock.now
        )
        #expect(mute.first == .event(.muted(true)))
        #expect(try server.open(mute.last) == #"{"payload":{"available":true,"player":{"min_buffer_ms":300,"muted":true,"output_delay_ms":0,"required_lead_time_ms":500,"supported_commands":["volume","mute"],"volume":40}},"type":"client/state"}"#)
        let local = session.setVolume(140, muted: false)
        #expect(session.volume == 100)
        #expect(try server.open(local.first) == #"{"payload":{"available":true,"player":{"min_buffer_ms":300,"muted":false,"output_delay_ms":0,"required_lead_time_ms":500,"supported_commands":["volume","mute"],"volume":100}},"type":"client/state"}"#)
    }

    @Test func streamLifecycleAndAudio() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        let header = Data([0, 0, 0, 0, 0, 0x5b, 0x8d, 0x80, 0, 0, 0, 0])
        // Audio before a stream started belongs to nothing and is dropped.
        #expect(session.receive(binary: try server.seal(type: 4, body: header + Data([1, 2, 3, 4])), at: clock.now) == [])
        let start = session.receive(
            binary: try server.seal(#"{"type":"stream/start","payload":{"player":{"codec":"pcm","sample_rate":48000,"channels":2,"bit_depth":16}}}"#),
            at: clock.now
        )
        #expect(start == [.event(.streamStarted(.pcm()))])
        #expect(session.streamFormat == SendspinAudioFormat(codec: "pcm", channels: 2, sampleRate: 48_000, bitDepth: 16))
        let audio = session.receive(binary: try server.seal(type: 4, body: header + Data([1, 2, 3, 4])), at: clock.now)
        #expect(audio == [.audio(SendspinAudioChunk(timestamp: 6_000_000, sendAhead: 0, audio: Data([1, 2, 3, 4])))])
        let cleared = session.receive(binary: try server.seal(#"{"type":"stream/clear","payload":{"roles":["player"],"from_timestamp":6500000}}"#), at: clock.now)
        #expect(cleared == [.event(.streamCleared(from: 6_500_000))])
        let foreign = session.receive(binary: try server.seal(#"{"type":"stream/end","payload":{"roles":["visualizer"]}}"#), at: clock.now)
        #expect(foreign == [])
        let ended = session.receive(binary: try server.seal(#"{"type":"stream/end","payload":{}}"#), at: clock.now)
        #expect(ended == [.event(.streamEnded)])
        #expect(session.streamFormat == nil)
        let unknown = session.receive(binary: try server.seal(#"{"type":"server/future","payload":{"x":1}}"#), at: clock.now)
        #expect(unknown == [])
    }

    @Test func fragmentedMessageFromTheServer() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        let json = Data(#"{"type":"group/update","payload":{"playback_state":"playing","group_name":"Haus"}}"#.utf8)
        let first = try server.seal(type: 1, body: Data([0x02, 0]) + json.prefix(20))
        let last = try server.seal(type: 1, body: Data([0x01]) + json.dropFirst(20))
        #expect(session.receive(binary: first, at: clock.now) == [])
        #expect(session.receive(binary: last, at: clock.now) == [.event(.group(playing: true, name: "Haus"))])
    }

    @Test func goodbyeIsEncryptedAndCloses() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        let outputs = session.goodbye(reason: "shutdown")
        #expect(try server.open(outputs.first) == #"{"payload":{"reason":"shutdown"},"type":"client/goodbye"}"#)
        #expect(outputs.last == .close(nil))
        #expect(session.tick() == [])
        #expect(session.receive(binary: Data([1, 2, 3]), at: clock.now) == [])
    }

    @Test func forgedMessageEndsTheConnection() throws {
        var session = session()
        var server = ScriptedServer()
        try activate(&session, &server)
        var forged = try server.seal(#"{"type":"stream/end","payload":{}}"#)
        forged[forged.count - 1] ^= 1
        #expect(session.receive(binary: forged, at: clock.now) == [.close(.protocolViolation("message failed authentication"))])
    }

    @Test func unpairedServerIsToldToPairWhenUnpairedAccessIsOff() throws {
        var session = session(unpairedAccess: false)
        var server = ScriptedServer()
        _ = try secure(&session, &server)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        let outputs = session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["playback"],"active_roles":["player@v1"]}}"#),
            at: clock.now
        )
        #expect(try server.open(outputs.first) == #"{"payload":{"reason":"pairing_required"},"type":"client/goodbye"}"#)
        #expect(outputs.last == .close(nil))
    }

    @Test func unknownActivityIsRefused() throws {
        var session = session()
        var server = ScriptedServer()
        _ = try secure(&session, &server)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        let outputs = session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["playback","firmware"],"active_roles":["player@v1"]}}"#),
            at: clock.now
        )
        #expect(try server.open(outputs.first) == #"{"payload":{"reason":"unauthorized"},"type":"client/goodbye"}"#)
        #expect(outputs.last == .close(nil))
    }

    @Test func pairingWithThePairingKeyStoresALongTermKey() throws {
        var session = session()
        var server = ScriptedServer()
        let events = try secure(
            &session, &server, pskId: SendspinPSK.identifier(for: SendspinVectors.pairingPSK), category: "pr", psk: SendspinVectors.pairingPSK
        )
        #expect(events == [.event(.secured(serverId: ScriptedServer.id, paired: false))])
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        let outputs = session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["pairing"],"active_roles":[],"pairing":{"method":"pairing_psk"}}}"#),
            at: clock.now
        )
        #expect(outputs.count == 3)
        #expect(outputs.first == .event(.activated(playerActive: false, playback: false)))
        #expect(try server.open(outputs[1]) == #"{"payload":{"pairing_index":1},"type":"client/pair-init"}"#)
        #expect(try server.open(outputs[2]) == #"{"payload":{"long_term_psk":"BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc"},"type":"client/pair-finalize"}"#)
        #expect(session.credentials.records.isEmpty)

        let finalized = session.receive(binary: try server.seal(#"{"type":"server/pair-finalize","payload":{}}"#), at: clock.now)
        let record = SendspinCredentials.Record(serverId: ScriptedServer.id, psk: longTerm, lastUsed: day)
        #expect(session.credentials.records == [record])
        #expect(finalized == [.event(.credentials(session.credentials)), .event(.paired)])
    }

    @Test func pairingAbortForgetsTheOfferedKey() throws {
        var session = session()
        var server = ScriptedServer()
        _ = try secure(
            &session, &server, pskId: SendspinPSK.identifier(for: SendspinVectors.pairingPSK), category: "pr", psk: SendspinVectors.pairingPSK
        )
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        try server.absorb(session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["pairing"],"active_roles":[],"pairing":{"method":"pairing_psk"}}}"#),
            at: clock.now
        ))
        #expect(session.receive(binary: try server.seal(#"{"type":"pair/abort","payload":{"reason":"timeout"}}"#), at: clock.now) == [])
        #expect(session.receive(binary: try server.seal(#"{"type":"server/pair-finalize","payload":{}}"#), at: clock.now) == [])
        #expect(session.credentials.records.isEmpty)
    }

    @Test func pairingUnderTheSentinelKeyIsAborted() throws {
        var session = session()
        var server = ScriptedServer()
        _ = try secure(&session, &server)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        let outputs = session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["pairing"],"active_roles":[],"pairing":{"method":"pairing_psk"}}}"#),
            at: clock.now
        )
        #expect(try server.open(outputs.last) == #"{"payload":{"reason":"method_not_supported"},"type":"pair/abort"}"#)
    }

    @Test func storedLongTermKeyReconnectsAsPairedAndUnpairRemovesIt() throws {
        let record = SendspinCredentials.Record(serverId: ScriptedServer.id, psk: longTerm, lastUsed: Date(timeIntervalSince1970: 5))
        var session = session(records: [record])
        var server = ScriptedServer()
        let events = try secure(&session, &server, pskId: SendspinPSK.identifier(for: longTerm), category: "lt", psk: longTerm)
        let used = SendspinCredentials.Record(serverId: ScriptedServer.id, psk: longTerm, lastUsed: day)
        #expect(session.credentials.records == [used])
        #expect(events == [.event(.secured(serverId: ScriptedServer.id, paired: true)), .event(.credentials(session.credentials))])
        #expect(session.isPaired)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        try server.absorb(session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["playback"],"active_roles":["player@v1"]}}"#),
            at: clock.now
        ))
        let outputs = session.receive(binary: try server.seal(#"{"type":"server/unpair","payload":{}}"#), at: clock.now)
        #expect(session.credentials.records.isEmpty)
        #expect(outputs.count == 3)
        #expect(outputs.first == .event(.credentials(session.credentials)))
        #expect(try server.open(outputs[1]) == #"{"payload":{"reason":"unpaired"},"type":"client/goodbye"}"#)
        #expect(outputs.last == .close(nil))
    }

    @Test func pairedServerMayNotAskForPairingAgain() throws {
        let record = SendspinCredentials.Record(serverId: ScriptedServer.id, psk: longTerm, lastUsed: day)
        var session = session(records: [record])
        var server = ScriptedServer()
        _ = try secure(&session, &server, pskId: SendspinPSK.identifier(for: longTerm), category: "lt", psk: longTerm)
        try server.absorb(session.receive(binary: try server.seal(#"{"type":"server/hello","payload":{"name":"Server"}}"#), at: clock.now))
        let outputs = session.receive(
            binary: try server.seal(#"{"type":"server/activate","payload":{"activities":["pairing"],"active_roles":[],"pairing":{"method":"pairing_psk"}}}"#),
            at: clock.now
        )
        #expect(try server.open(outputs.first) == #"{"payload":{"reason":"unauthorized"},"type":"client/goodbye"}"#)
    }

    @Test func unknownKeyFallsBackToTheSentinel() throws {
        var session = session()
        var server = ScriptedServer()
        let events = try secure(
            &session, &server, pskId: SendspinPSK.identifier(for: longTerm), category: "lt", psk: SendspinPSK.sentinel
        )
        #expect(events == [.event(.secured(serverId: ScriptedServer.id, paired: false))])
    }

    @Test func proxyAuthenticationComesFirst() {
        var session = session(proxyToken: "abc")
        #expect(text(session.start().first) == #"{"client_id":"VxR2nRFr92Q2rnS8eT0sMK0ZA8WaxSc4BcfiaYtBDDY","token":"abc","type":"auth"}"#)
        let next = session.receive(text: Data(#"{"type":"auth_ok"}"#.utf8))
        #expect(text(next.first) == #"{"payload":{"client_id":"VxR2nRFr92Q2rnS8eT0sMK0ZA8WaxSc4BcfiaYtBDDY","suite":"25519_AESGCM_SHA256","version":1},"type":"client/init"}"#)

        var refused = self.session(proxyToken: "abc")
        _ = refused.start()
        #expect(refused.receive(text: Data(#"{"type":"auth_invalid"}"#.utf8)) == [.close(.authenticationFailed)])
    }

    @Test func serverErrorAndBadServerIdEndTheSetup() {
        var rejected = session()
        _ = rejected.start()
        #expect(rejected.receive(text: Data(#"{"type":"server/error","payload":{"reason":"unsupported_version"}}"#.utf8)) == [.close(.rejected("unsupported_version"))])

        var short = session()
        _ = short.start()
        #expect(short.receive(text: Data(#"{"type":"server/init","payload":{"server_id":"abc","version":1}}"#.utf8)) == [.close(.protocolViolation("invalid server id"))])

        var version = session()
        _ = version.start()
        let next = Data(#"{"type":"server/init","payload":{"server_id":"\#(ScriptedServer.id)","version":2}}"#.utf8)
        #expect(version.receive(text: next) == [.close(.protocolViolation("unsupported protocol version"))])

        var early = session()
        _ = early.start()
        #expect(early.receive(binary: Data([1, 2, 3]), at: 0) == [.close(.protocolViolation("binary message before the handshake"))])
    }

    @Test func longNamesAreCutAtSixtyFourBytes() {
        #expect(SendspinText.truncated(String(repeating: "a", count: 70)) == String(repeating: "a", count: 64))
        #expect(SendspinText.truncated(String(repeating: "ä", count: 40)) == String(repeating: "ä", count: 32))
        #expect(SendspinText.truncated("iPhone") == "iPhone")
    }
}

@Suite("Sendspin: Anbindung")
struct SendspinClientTests {
    @Test func pairAppPlayerSendsTheToken() async throws {
        let token = try #require(SendspinPairingToken(clientKey: Data(0x00...0x1f), pairingPSK: SendspinVectors.pairingPSK))
        let sender = RecordingSender()
        try await MAClient(sender: sender).pairAppPlayer(token: token)
        #expect(sender.last?.command == "sendspin/pair_web_player")
        #expect(sender.last?.args == ["pairing_token": "SP:0AAAQEAYEAUDAOCAJBIFQYDIOB4IBCEQTCQKRMFYYDENBWHA5DYP6BYPC4PSOLZXH5DU6V97M5XXO74HR6LZ7J5PW674PT6X37T6757Y"])
    }

    @Test func proxyAddressFollowsTheServerAddress() throws {
        let secure = try #require(ServerAddress(userInput: "https://example.org/mass"))
        #expect(secure.sendspinURL.absoluteString == "wss://example.org/mass/sendspin")
        let plain = try #require(ServerAddress(userInput: "http://example.org:8095"))
        #expect(plain.sendspinURL.absoluteString == "ws://example.org:8095/sendspin")
    }
}
