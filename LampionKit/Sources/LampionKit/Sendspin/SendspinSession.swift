import Foundation

/// The Sendspin player protocol as a state machine without I/O: messages go in, messages and events come out.
///
/// The connection feeds it what the socket delivers and sends what it returns. Keeping the socket out makes
/// the handshake, the encryption and the clock exchange testable byte for byte.
public struct SendspinSession: Sendable {
    public struct Configuration: Sendable {
        /// The name the player is listed under; at most 64 bytes are sent.
        public var name: String
        public var deviceInfo: SendspinDeviceInfo?
        /// Formats in order of preference; the server picks the first it can produce.
        public var formats: [SendspinAudioFormat]
        /// Bytes of audio chunks the server may have outstanding.
        public var bufferCapacity: Int
        public var suite: NoiseSuite
        /// Set when connecting through the server's authenticated proxy instead of the Sendspin port.
        public var proxyToken: String?
        /// Whether a server that is not paired may play here.
        public var unpairedAccess: Bool
        public var requiredLeadTimeMs: Int
        public var minBufferMs: Int

        public init(
            name: String, deviceInfo: SendspinDeviceInfo? = nil, formats: [SendspinAudioFormat] = [.pcm()],
            bufferCapacity: Int = 1_200_000, suite: NoiseSuite = .aesGCM, proxyToken: String? = nil,
            unpairedAccess: Bool = true, requiredLeadTimeMs: Int = 500, minBufferMs: Int = 300
        ) {
            self.name = name
            self.deviceInfo = deviceInfo
            self.formats = formats
            self.bufferCapacity = bufferCapacity
            self.suite = suite
            self.proxyToken = proxyToken
            self.unpairedAccess = unpairedAccess
            self.requiredLeadTimeMs = requiredLeadTimeMs
            self.minBufferMs = minBufferMs
        }
    }

    public enum Event: Sendable, Equatable {
        /// The encrypted channel is up; `paired` tells whether a long-term key matched.
        case secured(serverId: String, paired: Bool)
        case serverName(String)
        /// The server declared what it uses the connection for.
        case activated(playerActive: Bool, playback: Bool)
        case clock(SendspinClockMapping)
        case streamStarted(SendspinAudioFormat)
        case streamCleared(from: Int64?)
        case streamEnded
        case group(playing: Bool, name: String?)
        case volume(Int)
        case muted(Bool)
        /// The credentials changed and need to be saved.
        case credentials(SendspinCredentials)
        case paired
    }

    public enum Output: Sendable, Equatable {
        case sendText(Data)
        case sendBinary(Data)
        case event(Event)
        case audio(SendspinAudioChunk)
        /// The connection is over; nil after an orderly goodbye.
        case close(SendspinError?)
    }

    private enum Phase {
        case idle, awaitingAuth, awaitingServerInit, awaitingHandshake, awaitingHello, awaitingActivate, active, closed
    }

    private struct Burst {
        var pending: Int64?
        var count = 0
        var best: SendspinTimeFilter.Sample?
    }

    static let burstSize = 8
    static let replyTimeoutMicros: Int64 = 1_000_000
    static let settledIntervalMicros: Int64 = 5_000_000
    static let startupIntervalMicros: Int64 = 300_000
    static let playerRole = "player@v1"

    private let configuration: Configuration
    public private(set) var credentials: SendspinCredentials
    public private(set) var volume: Int
    public private(set) var muted: Bool
    public private(set) var available = true
    public private(set) var timeFilter = SendspinTimeFilter()
    public private(set) var serverId: String?
    public private(set) var streamFormat: SendspinAudioFormat?

    private let now: @Sendable () -> Int64
    private let date: @Sendable () -> Date
    private let random: @Sendable () -> Data
    private let ephemeral: Data?

    private var phase = Phase.idle
    private var clientInit = Data()
    private var handshake: NoiseKKpsk2?
    private var transport: NoiseTransport?
    private var matched = SendspinPSKCategory.sentinel
    private var reassembler = SendspinReassembler()
    private var quiet = false
    private var activities: Set<String> = []
    private var activeRoles: [String] = []
    private var initialStateSent = false
    private var pairingIndex = 0
    private var pendingPairing: SendspinCredentials.Record?
    private var burst: Burst?
    private var nextBurst: Int64 = 0

    /// `now`, `date`, `random` and `ephemeral` are replaced in tests to fix the transcript.
    public init(
        configuration: Configuration, credentials: SendspinCredentials, volume: Int = 100, muted: Bool = false,
        now: @escaping @Sendable () -> Int64 = SendspinClock.now, date: @escaping @Sendable () -> Date = { Date() },
        random: @escaping @Sendable () -> Data = SendspinPSK.generate, ephemeral: Data? = nil
    ) {
        self.configuration = configuration
        self.credentials = credentials
        self.volume = max(0, min(100, volume))
        self.muted = muted
        self.now = now
        self.date = date
        self.random = random
        self.ephemeral = ephemeral
    }

    public var isPlayerActive: Bool { activeRoles.contains(Self.playerRole) }

    public var isPaired: Bool { matched == .longTerm }

    private var hasPlayback: Bool { activities.contains("playback") }

    // MARK: Input

    /// The first message, to send once the socket is open.
    public mutating func start() -> [Output] {
        guard phase == .idle else { return [] }
        if let token = configuration.proxyToken {
            phase = .awaitingAuth
            return [.sendText(SendspinOutgoing.encode(SendspinOutgoing.ProxyAuth(token: token, clientId: credentials.clientId)))]
        }
        return sendClientInit()
    }

    /// A text frame; only the cleartext handshake uses them.
    public mutating func receive(text: Data) -> [Output] {
        switch (phase, SendspinIncoming.parse(text)) {
        case (.awaitingAuth, .authOK):
            return sendClientInit()
        case (.awaitingAuth, _):
            return fail(.authenticationFailed)
        case (.awaitingServerInit, .serverInit(let payload)):
            return beginHandshake(payload, raw: text)
        case (.awaitingServerInit, .serverError(let reason)):
            return fail(.rejected(reason))
        case (.awaitingHandshake, .handshake(let message)):
            return finishHandshake(message)
        case (.closed, _), (.idle, _):
            return []
        default:
            return fail(.protocolViolation("unexpected cleartext message"))
        }
    }

    /// A binary frame, taken at local time `received` in microseconds.
    public mutating func receive(binary: Data, at received: Int64) -> [Output] {
        guard transport != nil, phase != .closed else {
            return phase == .closed ? [] : fail(.protocolViolation("binary message before the handshake"))
        }
        do {
            guard let plaintext = try transport?.receiving.decrypt(binary) else { return [] }
            guard let message = try reassembler.receive(plaintext) else { return [] }
            switch message.type {
            case SendspinBinaryType.json:
                return try handle(json: message.body, at: received)
            case SendspinBinaryType.audio:
                guard let chunk = SendspinAudioChunk(body: message.body) else {
                    throw SendspinError.protocolViolation("audio chunk too short")
                }
                guard streamFormat != nil, isPlayerActive, hasPlayback else { return [] }
                return [.audio(chunk)]
            default:
                return []
            }
        } catch let error as SendspinError {
            return fail(error)
        } catch {
            return fail(.protocolViolation("message failed authentication"))
        }
    }

    /// Drives the clock exchange; call a few times per second.
    public mutating func tick() -> [Output] {
        guard phase == .active, !quiet else { return [] }
        let time = now()
        if let pending = burst?.pending {
            // A reply that takes this long makes the whole burst worthless.
            if time - pending > Self.replyTimeoutMicros {
                burst = nil
                nextBurst = time + Self.startupIntervalMicros
            }
            return []
        }
        guard time >= nextBurst else { return [] }
        burst = Burst()
        nextBurst = time + (timeFilter.count < 4 ? Self.startupIntervalMicros : Self.settledIntervalMicros)
        return attempt { try $0.sendTime() }
    }

    /// Reports a volume or mute change made on the device.
    public mutating func setVolume(_ level: Int, muted isMuted: Bool) -> [Output] {
        volume = max(0, min(100, level))
        muted = isMuted
        return attempt { try $0.sendStateIfDue(force: true) }
    }

    /// Tells the server whether the device can take part in playback.
    public mutating func setAvailable(_ isAvailable: Bool) -> [Output] {
        guard available != isAvailable else { return [] }
        available = isAvailable
        return attempt { try $0.sendStateIfDue(force: true) }
    }

    /// Says goodbye and ends the session.
    public mutating func goodbye(reason: String = "shutdown") -> [Output] {
        guard transport != nil, phase != .closed else {
            phase = .closed
            return [.close(nil)]
        }
        let outputs = (try? seal("client/goodbye", SendspinOutgoing.Goodbye(reason: reason))) ?? []
        phase = .closed
        return outputs + [.close(nil)]
    }

    // MARK: Handshake

    private mutating func sendClientInit() -> [Output] {
        clientInit = SendspinOutgoing.message(
            "client/init", SendspinOutgoing.ClientInit(clientId: credentials.clientId, suite: configuration.suite)
        )
        phase = .awaitingServerInit
        return [.sendText(clientInit)]
    }

    private mutating func beginHandshake(_ payload: SendspinIncoming.ServerInit, raw: Data) -> [Output] {
        guard payload.version == 1 else { return fail(.protocolViolation("unsupported protocol version")) }
        guard payload.serverId.count == 43, let key = SendspinEncoding.data(base64URL: payload.serverId), key.count == 32 else {
            return fail(.protocolViolation("invalid server id"))
        }
        do {
            // The exact bytes of both init messages bind the cleartext exchange to the handshake.
            handshake = try NoiseKKpsk2(
                role: .responder, suite: configuration.suite, localStatic: credentials.privateKey,
                remoteStatic: key, prologue: clientInit + raw, ephemeral: ephemeral
            )
        } catch {
            return fail(.protocolViolation("invalid key"))
        }
        serverId = payload.serverId
        phase = .awaitingHandshake
        return []
    }

    private mutating func finishHandshake(_ message: Data) -> [Output] {
        do {
            let (reply, keys) = try respond(to: message, allowSentinelFallback: true)
            transport = keys
            phase = .awaitingHello
            let text = SendspinOutgoing.message("noise/handshake", SendspinOutgoing.Handshake(data: SendspinEncoding.base64URL(reply)))
            return [.sendText(text)] + securedEvents()
        } catch let error as SendspinError {
            return fail(error)
        } catch {
            return fail(.protocolViolation("handshake failed"))
        }
    }

    /// Reads Noise message 1, picks the key the server refers to and writes message 2.
    private mutating func respond(to message: Data, allowSentinelFallback: Bool) throws -> (Data, NoiseTransport) {
        guard var noise = handshake, let serverId else { throw SendspinError.protocolViolation("no handshake") }
        handshake = nil
        let payload = try noise.readMessage1(message)
        guard let reference = try? JSONDecoder().decode(SendspinIncoming.HandshakePayload.self, from: payload),
              let category = SendspinPSKCategory(rawValue: reference.pskCategory) else {
            throw SendspinError.protocolViolation("malformed handshake payload")
        }
        let psk: Data
        if let resolved = credentials.resolve(pskId: reference.pskId, category: category) {
            // A long-term key only counts for the server it was made with.
            if category == .longTerm, resolved.serverId != serverId {
                throw SendspinError.protocolViolation("key bound to another server")
            }
            psk = resolved.psk
            matched = category
        } else if allowSentinelFallback {
            // The server names a key this device lost; answering with the public key lets it offer pairing again.
            psk = SendspinPSK.sentinel
            matched = .sentinel
        } else {
            throw SendspinError.protocolViolation("unknown key")
        }
        return try noise.writeMessage2(payload: Data("{}".utf8), psk: psk)
    }

    private mutating func securedEvents() -> [Output] {
        guard let serverId else { return [] }
        var outputs: [Output] = [.event(.secured(serverId: serverId, paired: matched == .longTerm))]
        if matched == .longTerm, var record = credentials.record(forServer: serverId) {
            record.lastUsed = date()
            credentials.store(record)
            outputs.append(.event(.credentials(credentials)))
        }
        return outputs
    }

    /// Runs a second handshake inside the channel; the old keys still carry message 2.
    private mutating func rehandshake(_ message: Data) throws -> [Output] {
        guard let current = transport, let serverId, let key = SendspinEncoding.data(base64URL: serverId) else {
            throw SendspinError.protocolViolation("no channel")
        }
        handshake = try NoiseKKpsk2(
            role: .responder, suite: configuration.suite, localStatic: credentials.privateKey,
            remoteStatic: key, prologue: current.handshakeHash, ephemeral: ephemeral
        )
        let (reply, keys) = try respond(to: message, allowSentinelFallback: false)
        let outputs = try seal("noise/handshake", SendspinOutgoing.Handshake(data: SendspinEncoding.base64URL(reply)))
        transport = keys
        // Nothing but the handshake may be sent until the server activates the new session.
        quiet = true
        burst = nil
        pairingIndex = 0
        pendingPairing = nil
        return outputs + securedEvents()
    }

    // MARK: Messages

    private mutating func handle(json: Data, at received: Int64) throws -> [Output] {
        let message = SendspinIncoming.parse(json)
        switch (phase, message) {
        case (.awaitingHello, .serverHello(let hello)):
            phase = .awaitingActivate
            return try sendHello() + [.event(.serverName(hello.name))]
        case (.awaitingHello, _):
            throw SendspinError.protocolViolation("expected server/hello")
        case (.awaitingActivate, .activate(let payload)):
            phase = .active
            return try apply(payload)
        case (.awaitingActivate, _):
            throw SendspinError.protocolViolation("expected server/activate")
        case (.active, .activate(let payload)):
            return try apply(payload)
        case (.active, .handshake(let noise)):
            return try rehandshake(noise)
        case (.active, .serverTime(let payload)):
            return try handle(time: payload, at: received)
        case (.active, .streamStart(let payload)):
            guard let format = payload.player, isPlayerActive, hasPlayback else { return [] }
            streamFormat = format
            return [.event(.streamStarted(format))]
        case (.active, .streamClear(let payload)):
            guard streamFormat != nil, payload.roles?.contains("player") ?? true else { return [] }
            return [.event(.streamCleared(from: payload.fromTimestamp))]
        case (.active, .streamEnd(let payload)):
            guard streamFormat != nil, payload.roles?.contains("player") ?? true else { return [] }
            streamFormat = nil
            return [.event(.streamEnded)]
        case (.active, .groupUpdate(let payload)):
            return [.event(.group(playing: payload.playbackState == "playing", name: payload.groupName))]
        case (.active, .serverCommand(let payload)):
            return try handle(command: payload.player)
        case (.active, .unpair):
            return unpair()
        case (.active, .pairFinalize):
            guard let record = pendingPairing else { return [] }
            pendingPairing = nil
            credentials.store(record)
            return [.event(.credentials(credentials)), .event(.paired)]
        case (.active, .pairAbort):
            pendingPairing = nil
            return []
        default:
            return []
        }
    }

    private func allowed(_ set: Set<String>) -> Bool {
        if matched == .longTerm { return set.isSubset(of: ["playback"]) }
        return set.isSubset(of: configuration.unpairedAccess ? ["playback", "pairing"] : ["pairing"])
    }

    private mutating func apply(_ payload: SendspinIncoming.Activate) throws -> [Output] {
        let declared = Set(payload.activities)
        let capable = allowed(declared.union(["playback"]))
        let roles = payload.activeRoles ?? (capable ? activeRoles : [])
        guard declared.isSubset(of: ["playback", "pairing"]), allowed(declared), roles.isEmpty || capable else {
            // An unpaired server that would be let in with unpaired access is told to pair first.
            let needsPairing = matched != .longTerm && !configuration.unpairedAccess
                && declared.isSubset(of: ["playback", "pairing"])
            return goodbye(reason: needsPairing ? "pairing_required" : "unauthorized")
        }
        let wasActive = isPlayerActive
        activities = declared
        activeRoles = roles
        quiet = false
        pendingPairing = nil
        var outputs: [Output] = []
        if streamFormat != nil, !isPlayerActive {
            streamFormat = nil
            outputs.append(.event(.streamEnded))
        }
        outputs.append(.event(.activated(playerActive: isPlayerActive, playback: hasPlayback)))
        if declared.contains("pairing") {
            outputs += try startPairing(method: payload.pairing?.method)
        }
        outputs += try sendStateIfDue(force: isPlayerActive && !wasActive)
        return outputs
    }

    /// The pairing-key method: the handshake already proved both sides, so the new key is sent right away.
    private mutating func startPairing(method: String?) throws -> [Output] {
        pairingIndex += 1
        guard method == "pairing_psk", matched == .pairing, let serverId else {
            return try seal("pair/abort", SendspinOutgoing.PairAbort(reason: "method_not_supported"))
        }
        let psk = random()
        guard psk.count == 32, psk != SendspinPSK.sentinel, psk != credentials.pairingPSK else {
            return try seal("pair/abort", SendspinOutgoing.PairAbort(reason: "method_not_supported"))
        }
        pendingPairing = SendspinCredentials.Record(serverId: serverId, psk: psk, lastUsed: date())
        return try seal("client/pair-init", SendspinOutgoing.PairInit(pairingIndex: pairingIndex))
            + seal("client/pair-finalize", SendspinOutgoing.PairFinalize(longTermPSK: SendspinEncoding.base64URL(psk)))
    }

    private mutating func unpair() -> [Output] {
        guard matched == .longTerm, let serverId else { return [] }
        credentials.removeRecord(forServer: serverId)
        return [.event(.credentials(credentials))] + goodbye(reason: "unpaired")
    }

    private mutating func handle(command: SendspinIncoming.PlayerCommand?) throws -> [Output] {
        guard let command, isPlayerActive else { return [] }
        switch command.command {
        case "volume":
            guard let level = command.volume else { return [] }
            volume = max(0, min(100, level))
            return [.event(.volume(volume))] + (try sendStateIfDue(force: true))
        case "mute":
            guard let mute = command.mute else { return [] }
            muted = mute
            return [.event(.muted(muted))] + (try sendStateIfDue(force: true))
        default:
            return []
        }
    }

    // MARK: Clock

    private mutating func sendTime() throws -> [Output] {
        let time = now()
        burst?.pending = time
        return try seal("client/time", SendspinOutgoing.ClientTime(clientTransmitted: time))
    }

    private mutating func handle(time payload: SendspinIncoming.ServerTime, at received: Int64) throws -> [Output] {
        guard var current = burst, current.pending == payload.clientTransmitted else { return [] }
        let sample = SendspinTimeFilter.Sample(
            clientTransmitted: payload.clientTransmitted, serverReceived: payload.serverReceived,
            serverTransmitted: payload.serverTransmitted, clientReceived: received
        )
        if sample.maxError > 0, sample.maxError < (current.best?.maxError ?? .max) { current.best = sample }
        current.count += 1
        current.pending = nil
        guard current.count >= Self.burstSize else {
            burst = current
            return quiet ? [] : try sendTime()
        }
        // Only the exchange with the shortest round trip of a full burst feeds the filter.
        burst = nil
        guard let best = current.best, timeFilter.update(best) else { return [] }
        return [.event(.clock(timeFilter.mapping))] + (try sendStateIfDue(force: false))
    }

    // MARK: Output

    private mutating func sendHello() throws -> [Output] {
        try seal("client/hello", SendspinOutgoing.ClientHello(
            name: SendspinText.truncated(configuration.name),
            deviceInfo: configuration.deviceInfo,
            supportedRoles: [Self.playerRole],
            playerSupport: SendspinOutgoing.PlayerSupport(
                supportedFormats: configuration.formats, bufferCapacity: configuration.bufferCapacity
            ),
            unpairedAccess: SendspinOutgoing.UnpairedAccess(enabled: configuration.unpairedAccess)
        ))
    }

    /// The first state waits for the clock; later ones go out when something changed.
    private mutating func sendStateIfDue(force: Bool) throws -> [Output] {
        guard phase == .active, !quiet, !activeRoles.isEmpty, timeFilter.count >= 1 else { return [] }
        guard force || !initialStateSent else { return [] }
        initialStateSent = true
        let player = isPlayerActive ? SendspinOutgoing.PlayerState(
            volume: volume, muted: muted,
            requiredLeadTimeMs: configuration.requiredLeadTimeMs, minBufferMs: configuration.minBufferMs
        ) : nil
        return try seal("client/state", SendspinOutgoing.ClientState(available: available, player: player))
    }

    private mutating func seal<T: Encodable>(_ type: String, _ payload: T) throws -> [Output] {
        guard var keys = transport else { throw SendspinError.protocolViolation("no channel") }
        var outputs: [Output] = []
        for part in SendspinReassembler.split(type: SendspinBinaryType.json, body: SendspinOutgoing.message(type, payload)) {
            outputs.append(.sendBinary(try keys.sending.encrypt(part)))
        }
        transport = keys
        return outputs
    }

    private mutating func attempt(_ body: (inout SendspinSession) throws -> [Output]) -> [Output] {
        do {
            return try body(&self)
        } catch let error as SendspinError {
            return fail(error)
        } catch {
            return fail(.protocolViolation("encryption failed"))
        }
    }

    private mutating func fail(_ error: SendspinError) -> [Output] {
        guard phase != .closed else { return [] }
        phase = .closed
        transport = nil
        return [.close(error)]
    }
}
