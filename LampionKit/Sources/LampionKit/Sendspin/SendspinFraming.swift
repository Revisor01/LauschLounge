import Foundation

/// Errors that end a Sendspin connection.
public enum SendspinError: Error, Equatable, Sendable {
    /// The server refused the first message, with its reason.
    case rejected(String)
    /// The peer broke the protocol.
    case protocolViolation(String)
    /// The server asked for something this client does not grant.
    case unauthorized
    /// The proxy did not accept the token.
    case authenticationFailed
    case timedOut
    case transport(String)
}

/// First byte of every decrypted binary message.
enum SendspinBinaryType {
    static let json: UInt8 = 0
    static let fragment: UInt8 = 1
    static let audio: UInt8 = 4

    static let fragmentLast: UInt8 = 0x01
    static let fragmentFirst: UInt8 = 0x02
    static let fragmentReserved: UInt8 = 0xFC

    /// The Noise limit of 65535 bytes minus the authentication tag.
    static let maxPlaintext = 65_535 - 16
}

/// One chunk of encoded audio and the server time its first sample is due.
public struct SendspinAudioChunk: Sendable, Equatable {
    public let timestamp: Int64
    public let sendAhead: UInt32
    public let audio: Data

    public init(timestamp: Int64, sendAhead: UInt32, audio: Data) {
        self.timestamp = timestamp
        self.sendAhead = sendAhead
        self.audio = audio
    }

    /// Parses the body after the type byte: an 8-byte timestamp, 4 bytes of send-ahead, then audio.
    init?(body: Data) {
        guard body.count >= 12 else { return nil }
        let bytes = [UInt8](body.prefix(12))
        timestamp = Int64(bitPattern: bytes[0..<8].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) })
        sendAhead = bytes[8..<12].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        audio = Data(body.dropFirst(12))
    }
}

/// Puts fragmented binary messages back together.
struct SendspinReassembler: Sendable {
    /// A message larger than this ends the connection.
    static let limit = 16 * 1024 * 1024

    private var type: UInt8?
    private var buffer = Data()

    /// Takes one decrypted message; returns a complete one, or nil while a fragmented message is in flight.
    mutating func receive(_ plaintext: Data) throws -> (type: UInt8, body: Data)? {
        guard let first = plaintext.first else { throw SendspinError.protocolViolation("empty binary message") }
        guard first == SendspinBinaryType.fragment else {
            guard type == nil else { throw SendspinError.protocolViolation("message inside a fragmented message") }
            return (first, Data(plaintext.dropFirst()))
        }
        guard plaintext.count >= 2 else { throw SendspinError.protocolViolation("fragment without flags") }
        let flags = plaintext[plaintext.startIndex + 1]
        guard flags & SendspinBinaryType.fragmentReserved == 0 else { throw SendspinError.protocolViolation("reserved fragment flag") }
        var data = plaintext.dropFirst(2)
        if flags & SendspinBinaryType.fragmentFirst != 0 {
            guard type == nil else { throw SendspinError.protocolViolation("fragmented message restarted") }
            guard let original = data.first else { throw SendspinError.protocolViolation("fragment without type") }
            guard original != SendspinBinaryType.fragment else { throw SendspinError.protocolViolation("fragment of a fragment") }
            type = original
            buffer = Data()
            data = data.dropFirst()
        } else if type == nil {
            throw SendspinError.protocolViolation("fragment without a start")
        }
        buffer.append(data)
        guard buffer.count <= Self.limit else { throw SendspinError.protocolViolation("fragmented message too large") }
        guard flags & SendspinBinaryType.fragmentLast != 0, let complete = type else { return nil }
        defer {
            type = nil
            buffer = Data()
        }
        return (complete, buffer)
    }

    /// Splits a typed message into plaintexts that each fit one Noise message.
    static func split(type: UInt8, body: Data) -> [Data] {
        let limit = SendspinBinaryType.maxPlaintext
        guard body.count + 1 > limit else { return [Data([type]) + body] }
        var parts: [Data] = []
        var rest = body[...]
        var first = true
        while !rest.isEmpty {
            let room = limit - (first ? 3 : 2)
            let piece = rest.prefix(room)
            rest = rest.dropFirst(piece.count)
            var flags: UInt8 = first ? SendspinBinaryType.fragmentFirst : 0
            if rest.isEmpty { flags |= SendspinBinaryType.fragmentLast }
            var part = Data([SendspinBinaryType.fragment, flags])
            if first { part.append(type) }
            part.append(piece)
            parts.append(part)
            first = false
        }
        return parts
    }
}
