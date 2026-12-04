import Foundation

/// Chapters inside an MP3's ID3v2 tag (CHAP frames, ID3v2.3 and 2.4), with title, link and picture.
public enum ID3Chapters {
    public struct Found: Sendable, Equatable {
        public let start: Double
        public let end: Double?
        public let title: String
        public let url: String?
        public let picture: Data?
    }

    /// The whole tag's length, header included, from its first ten bytes; nil when the file has none.
    public static func tagLength(header: Data) -> Int? {
        let bytes = [UInt8](header.prefix(10))
        guard bytes.count == 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return nil }
        let size = syncsafe(bytes[6...9])
        let footer = bytes[5] & 0x10 != 0 ? 10 : 0
        return 10 + size + footer
    }

    public static func parse(_ tag: Data) -> [Found] {
        let bytes = [UInt8](tag)
        guard bytes.count >= 10, tagLength(header: tag) != nil else { return [] }
        let version = bytes[3]
        guard version == 3 || version == 4 else { return [] }
        var index = 10
        // An extended header sits before the frames when its flag is set.
        if bytes[5] & 0x40 != 0, bytes.count >= 14 {
            let size = version == 4 ? syncsafe(bytes[10...13]) : plain(bytes[10...13]) + 4
            index += size
        }
        let end = min(bytes.count, tagLength(header: tag) ?? bytes.count)
        var found: [Found] = []
        for frame in frames(bytes, from: index, to: end, version: version) where frame.id == "CHAP" {
            if let chapter = chapter(frame.body, version: version) { found.append(chapter) }
        }
        return found.sorted { $0.start < $1.start }
    }

    private struct Frame { let id: String; let body: ArraySlice<UInt8> }

    private static func frames(_ bytes: [UInt8], from start: Int, to end: Int, version: UInt8) -> [Frame] {
        var result: [Frame] = []
        var index = start
        while index + 10 <= end {
            let idBytes = bytes[index..<index + 4]
            guard idBytes.allSatisfy({ (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) }) else { break }
            let size = version == 4 ? syncsafe(bytes[index + 4..<index + 8]) : plain(bytes[index + 4..<index + 8])
            let bodyStart = index + 10
            guard size >= 0, bodyStart + size <= end else { break }
            result.append(Frame(id: String(decoding: idBytes, as: UTF8.self), body: bytes[bodyStart..<bodyStart + size]))
            index = bodyStart + size
        }
        return result
    }

    private static func chapter(_ body: ArraySlice<UInt8>, version: UInt8) -> Found? {
        guard let zero = body.firstIndex(of: 0), zero + 17 <= body.endIndex else { return nil }
        let startMs = plain(body[zero + 1..<zero + 5])
        let endMs = plain(body[zero + 5..<zero + 9])
        let inner = Array(body[(zero + 17)...])
        var title = "", url: String?, picture: Data?
        for frame in frames(inner, from: 0, to: inner.count, version: version) {
            switch frame.id {
            case "TIT2": title = text(frame.body)
            case "WXXX": url = link(frame.body)
            case "APIC": picture = image(frame.body)
            default: break
            }
        }
        return Found(
            start: Double(startMs) / 1000, end: endMs > startMs ? Double(endMs) / 1000 : nil,
            title: title, url: url, picture: picture
        )
    }

    // MARK: Fields

    private static func text(_ body: ArraySlice<UInt8>) -> String {
        guard let encoding = body.first else { return "" }
        return decode(body.dropFirst(), encoding: encoding).trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
    }

    private static func link(_ body: ArraySlice<UInt8>) -> String? {
        guard let encoding = body.first else { return nil }
        let rest = body.dropFirst()
        let after = terminator(in: rest, encoding: encoding).map { rest[$0...] } ?? rest[rest.endIndex...]
        let url = String(decoding: after.prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }

    private static func image(_ body: ArraySlice<UInt8>) -> Data? {
        guard let encoding = body.first else { return nil }
        var rest = body.dropFirst()
        guard let mimeEnd = rest.firstIndex(of: 0) else { return nil }
        rest = rest[(mimeEnd + 1)...]
        guard !rest.isEmpty else { return nil }
        rest = rest.dropFirst()
        guard let descriptionEnd = terminator(in: rest, encoding: encoding) else { return nil }
        let data = rest[descriptionEnd...]
        return data.isEmpty ? nil : Data(data)
    }

    /// Where the text after a terminated string begins: one zero byte, or two for UTF-16.
    private static func terminator(in bytes: ArraySlice<UInt8>, encoding: UInt8) -> Int? {
        if encoding == 1 || encoding == 2 {
            var index = bytes.startIndex
            while index + 1 < bytes.endIndex {
                if bytes[index] == 0, bytes[index + 1] == 0 { return index + 2 }
                index += 2
            }
            return nil
        }
        return bytes.firstIndex(of: 0).map { $0 + 1 }
    }

    private static func decode(_ bytes: ArraySlice<UInt8>, encoding: UInt8) -> String {
        let data = Data(bytes)
        switch encoding {
        case 1: return String(data: data, encoding: .utf16) ?? ""
        case 2: return String(data: data, encoding: .utf16BigEndian) ?? ""
        case 3: return String(decoding: data, as: UTF8.self)
        default: return String(data: data, encoding: .isoLatin1) ?? ""
        }
    }

    private static func syncsafe(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { ($0 << 7) | Int($1 & 0x7F) }
    }

    private static func plain(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { ($0 << 8) | Int($1) }
    }
}
