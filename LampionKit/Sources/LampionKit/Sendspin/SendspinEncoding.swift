import Foundation

/// Text encodings the Sendspin protocol uses for keys and tokens.
public enum SendspinEncoding {
    /// Base64url without padding.
    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Decodes base64url, with or without padding.
    public static func data(base64URL text: String) -> Data? {
        guard !text.contains("+"), !text.contains("/") else { return nil }
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        guard !value.contains("=") || value.count % 4 == 0 else { return nil }
        value += String(repeating: "=", count: (4 - value.count % 4) % 4)
        return Data(base64Encoded: value)
    }

    private static let base32Alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)

    /// RFC 4648 base32 without padding.
    public static func base32(_ data: Data) -> String {
        var output: [UInt8] = []
        var buffer: UInt32 = 0
        var bits: UInt32 = 0
        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 {
                output.append(base32Alphabet[Int((buffer >> (bits - 5)) & 31)])
                bits -= 5
            }
        }
        if bits > 0 { output.append(base32Alphabet[Int((buffer << (5 - bits)) & 31)]) }
        return String(decoding: output, as: UTF8.self)
    }

    /// Decodes unpadded base32; nil for characters outside the alphabet.
    public static func data(base32 text: String) -> Data? {
        var output = Data()
        var buffer: UInt32 = 0
        var bits: UInt32 = 0
        for character in text.utf8 {
            guard let value = base32Alphabet.firstIndex(of: character) else { return nil }
            buffer = (buffer << 5) | UInt32(value)
            bits += 5
            if bits >= 8 {
                output.append(UInt8((buffer >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return output
    }
}

/// A version 0 pairing token: the client key and its pairing PSK, as the operator or the server reads it.
public struct SendspinPairingToken: Sendable, Equatable {
    public let clientKey: Data
    public let pairingPSK: Data

    public init?(clientKey: Data, pairingPSK: Data) {
        guard clientKey.count == 32, pairingPSK.count == 32 else { return nil }
        self.clientKey = Data(clientKey)
        self.pairingPSK = Data(pairingPSK)
    }

    /// The token text, drawn from the QR alphanumeric set.
    public var text: String {
        "SP:0" + SendspinEncoding.base32(clientKey + pairingPSK).replacingOccurrences(of: "2", with: "9")
    }

    /// Parses operator input leniently: case, surrounding space and the prefix do not matter.
    public init?(text: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.allSatisfy(\.isASCII) else { return nil }
        value = value.uppercased()
        if value.hasPrefix("SP:") { value.removeFirst(3) }
        guard value.first == "0" else { return nil }
        value.removeFirst()
        guard let payload = SendspinEncoding.data(base32: value.replacingOccurrences(of: "9", with: "2")),
              payload.count >= 64 else { return nil }
        self.init(clientKey: payload.prefix(32), pairingPSK: payload.dropFirst(32).prefix(32))
    }
}
