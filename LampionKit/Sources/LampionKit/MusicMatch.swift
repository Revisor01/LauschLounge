import Foundation

/// Finds the same artist and album on another source by name, since sources share no identifiers.
public enum MusicMatch {
    /// A name without case, accents, bracketed additions and punctuation.
    public static func key(_ name: String) -> String {
        var text = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        while let open = text.firstIndex(where: { $0 == "(" || $0 == "[" }),
              let close = text[open...].firstIndex(where: { $0 == ")" || $0 == "]" }) {
            text.removeSubrange(open...close)
        }
        return text.unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(String.init).joined()
    }

    /// The first artist with the same name; a near one could be someone else entirely.
    public static func artist(named name: String, among candidates: [MediaItem]) -> MediaItem? {
        let wanted = key(name)
        guard !wanted.isEmpty else { return nil }
        return candidates.first { $0.mediaType == .artist && key($0.name) == wanted }
    }

    /// Albums from a search whose own artist carries the name, not samplers that merely mention it.
    public static func albums(by artist: String, among candidates: [MediaItem]) -> [MediaItem] {
        let wanted = key(artist)
        guard !wanted.isEmpty else { return [] }
        return candidates.filter { $0.mediaType == .album && $0.artists.contains { key($0.name) == wanted } }
    }

    /// Albums of the other source that the own library lacks, each once.
    public static func missing(_ others: [MediaItem], from own: [MediaItem]) -> [MediaItem] {
        var seen = Set(own.map { key($0.name) })
        return others.filter { seen.insert(key($0.name)).inserted }
    }
}
