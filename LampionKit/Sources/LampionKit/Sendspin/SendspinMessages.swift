import Foundation

/// An audio format a player offers or a stream uses.
public struct SendspinAudioFormat: Codable, Sendable, Equatable {
    public var codec: String
    public var channels: Int
    public var sampleRate: Int
    public var bitDepth: Int

    public init(codec: String, channels: Int, sampleRate: Int, bitDepth: Int) {
        self.codec = codec
        self.channels = channels
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
    }

    /// Uncompressed 16-bit audio, which every server must be able to send.
    public static func pcm(sampleRate: Int = 48_000, channels: Int = 2) -> SendspinAudioFormat {
        SendspinAudioFormat(codec: "pcm", channels: channels, sampleRate: sampleRate, bitDepth: 16)
    }

    enum CodingKeys: String, CodingKey {
        case codec, channels
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
    }
}

/// How the device describes itself to the server.
public struct SendspinDeviceInfo: Codable, Sendable, Equatable {
    public var productName: String?
    public var manufacturer: String?
    public var softwareVersion: String?

    public init(productName: String?, manufacturer: String?, softwareVersion: String?) {
        self.productName = productName.map { SendspinText.truncated($0) }
        self.manufacturer = manufacturer.map { SendspinText.truncated($0) }
        self.softwareVersion = softwareVersion.map { SendspinText.truncated($0) }
    }

    enum CodingKeys: String, CodingKey {
        case productName = "product_name"
        case manufacturer
        case softwareVersion = "software_version"
    }
}

/// Length limits of text fields.
public enum SendspinText {
    /// Cuts a text to a byte length without splitting a character.
    public static func truncated(_ text: String, maxBytes: Int = 64) -> String {
        var result = text
        while result.utf8.count > maxBytes { result.removeLast() }
        return result
    }
}

/// The messages this client sends. Each one encodes to the `type` and `payload` envelope.
enum SendspinOutgoing {
    struct Envelope<Payload: Encodable>: Encodable {
        let type: String
        let payload: Payload
    }

    struct Empty: Codable, Equatable {}

    struct ProxyAuth: Encodable {
        let type = "auth"
        let token: String
        let clientId: String

        enum CodingKeys: String, CodingKey {
            case type, token
            case clientId = "client_id"
        }
    }

    struct ClientInit: Encodable {
        let clientId: String
        let version = 1
        let suite: NoiseSuite

        enum CodingKeys: String, CodingKey {
            case clientId = "client_id"
            case version, suite
        }
    }

    struct Handshake: Codable {
        let data: String
    }

    struct PlayerSupport: Encodable {
        let supportedFormats: [SendspinAudioFormat]
        let bufferCapacity: Int

        enum CodingKeys: String, CodingKey {
            case supportedFormats = "supported_formats"
            case bufferCapacity = "buffer_capacity"
        }
    }

    struct PairMethodDescriptor: Encodable {}

    struct PairMethods: Encodable {
        let pairingPSK = PairMethodDescriptor()

        enum CodingKeys: String, CodingKey {
            case pairingPSK = "pairing_psk"
        }
    }

    struct UnpairedAccess: Encodable {
        let enabled: Bool
    }

    struct ClientHello: Encodable {
        let name: String
        let deviceInfo: SendspinDeviceInfo?
        let supportedRoles: [String]
        let playerSupport: PlayerSupport
        let supportedPairMethods = PairMethods()
        let unpairedAccess: UnpairedAccess

        enum CodingKeys: String, CodingKey {
            case name
            case deviceInfo = "device_info"
            case supportedRoles = "supported_roles"
            case playerSupport = "player@v1_support"
            case supportedPairMethods = "supported_pair_methods"
            case unpairedAccess = "unpaired_access"
        }
    }

    struct ClientTime: Encodable {
        let clientTransmitted: Int64

        enum CodingKeys: String, CodingKey {
            case clientTransmitted = "client_transmitted"
        }
    }

    struct PlayerState: Encodable {
        let volume: Int
        let muted: Bool
        let outputDelayMs = 0
        let requiredLeadTimeMs: Int
        let minBufferMs: Int
        let supportedCommands = ["volume", "mute"]

        enum CodingKeys: String, CodingKey {
            case volume, muted
            case outputDelayMs = "output_delay_ms"
            case requiredLeadTimeMs = "required_lead_time_ms"
            case minBufferMs = "min_buffer_ms"
            case supportedCommands = "supported_commands"
        }
    }

    struct ClientState: Encodable {
        let available: Bool
        let player: PlayerState?
    }

    struct Goodbye: Encodable {
        let reason: String
    }

    struct PairInit: Encodable {
        let pairingIndex: Int

        enum CodingKeys: String, CodingKey {
            case pairingIndex = "pairing_index"
        }
    }

    struct PairFinalize: Encodable {
        let longTermPSK: String

        enum CodingKeys: String, CodingKey {
            case longTermPSK = "long_term_psk"
        }
    }

    struct PairAbort: Encodable {
        let reason: String
    }

    /// Sorted keys keep the bytes stable, which the handshake prologue and the tests rely on.
    static func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)) ?? Data("{}".utf8)
    }

    static func message<T: Encodable>(_ type: String, _ payload: T) -> Data {
        encode(Envelope(type: type, payload: payload))
    }
}

/// The messages this client reads from a server; unknown ones and unknown fields are ignored.
enum SendspinIncoming: Equatable {
    struct ServerInit: Decodable, Equatable {
        let serverId: String
        let version: Int

        enum CodingKeys: String, CodingKey {
            case serverId = "server_id"
            case version
        }
    }

    struct ServerError: Decodable, Equatable {
        let reason: String?
    }

    struct HandshakePayload: Decodable, Equatable {
        let pskId: String
        let pskCategory: String

        enum CodingKeys: String, CodingKey {
            case pskId = "psk_id"
            case pskCategory = "psk_category"
        }
    }

    struct ServerHello: Decodable, Equatable {
        let name: String
    }

    struct Pairing: Decodable, Equatable {
        let method: String
    }

    struct Activate: Decodable, Equatable {
        let activities: [String]
        let activeRoles: [String]?
        let pairing: Pairing?

        enum CodingKeys: String, CodingKey {
            case activities
            case activeRoles = "active_roles"
            case pairing
        }
    }

    struct ServerTime: Decodable, Equatable {
        let clientTransmitted: Int64
        let serverReceived: Int64
        let serverTransmitted: Int64

        enum CodingKeys: String, CodingKey {
            case clientTransmitted = "client_transmitted"
            case serverReceived = "server_received"
            case serverTransmitted = "server_transmitted"
        }
    }

    struct StreamStart: Decodable, Equatable {
        let player: SendspinAudioFormat?
    }

    struct StreamClear: Decodable, Equatable {
        let fromTimestamp: Int64?
        let roles: [String]?

        enum CodingKeys: String, CodingKey {
            case fromTimestamp = "from_timestamp"
            case roles
        }
    }

    struct StreamEnd: Decodable, Equatable {
        let roles: [String]?
    }

    struct GroupUpdate: Decodable, Equatable {
        let playbackState: String?
        let groupId: String?
        let groupName: String?

        enum CodingKeys: String, CodingKey {
            case playbackState = "playback_state"
            case groupId = "group_id"
            case groupName = "group_name"
        }
    }

    struct PlayerCommand: Decodable, Equatable {
        let command: String
        let volume: Int?
        let mute: Bool?
    }

    struct ServerCommand: Decodable, Equatable {
        let player: PlayerCommand?
    }

    case authOK
    case serverInit(ServerInit)
    case serverError(String)
    case handshake(Data)
    case serverHello(ServerHello)
    case activate(Activate)
    case serverTime(ServerTime)
    case streamStart(StreamStart)
    case streamClear(StreamClear)
    case streamEnd(StreamEnd)
    case groupUpdate(GroupUpdate)
    case serverCommand(ServerCommand)
    case unpair
    case pairFinalize
    case pairAbort
    case unknown(String)
    case malformed

    private struct Head: Decodable {
        let type: String
    }

    private struct Body<Payload: Decodable>: Decodable {
        let payload: Payload
    }

    /// Parses one JSON message. A known type with a broken payload is malformed, an unknown type is not.
    static func parse(_ data: Data) -> SendspinIncoming {
        let decoder = JSONDecoder()
        guard let head = try? decoder.decode(Head.self, from: data) else { return .malformed }
        func payload<T: Decodable>(_ type: T.Type, _ make: (T) -> SendspinIncoming) -> SendspinIncoming {
            guard let body = try? decoder.decode(Body<T>.self, from: data) else { return .malformed }
            return make(body.payload)
        }
        switch head.type {
        case "auth_ok": return .authOK
        case "server/init": return payload(ServerInit.self) { .serverInit($0) }
        case "server/error": return payload(ServerError.self) { .serverError($0.reason ?? "") }
        case "noise/handshake":
            return payload(SendspinOutgoing.Handshake.self) {
                SendspinEncoding.data(base64URL: $0.data).map { .handshake($0) } ?? .malformed
            }
        case "server/hello": return payload(ServerHello.self) { .serverHello($0) }
        case "server/activate": return payload(Activate.self) { .activate($0) }
        case "server/time": return payload(ServerTime.self) { .serverTime($0) }
        case "stream/start": return payload(StreamStart.self) { .streamStart($0) }
        case "stream/clear": return payload(StreamClear.self) { .streamClear($0) }
        case "stream/end": return payload(StreamEnd.self) { .streamEnd($0) }
        case "group/update": return payload(GroupUpdate.self) { .groupUpdate($0) }
        case "server/command": return payload(ServerCommand.self) { .serverCommand($0) }
        case "server/unpair": return .unpair
        case "server/pair-finalize": return .pairFinalize
        case "pair/abort": return .pairAbort
        default: return .unknown(head.type)
        }
    }
}
