import Foundation

/// What was typed into a search: matched as a whole, else word by word in any order, umlauts written either way.
public struct SearchQuery: Sendable, Equatable {
    public let text: String
    /// Folded words, as typed.
    public let words: [String]
    private let folded: String
    private let rawWords: [String]

    public init(_ raw: String) {
        text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        folded = Self.fold(text)
        rawWords = text.split(whereSeparator: Self.separates).map(String.init)
        words = folded.split(whereSeparator: Self.separates).map(String.init)
    }

    public var isUsable: Bool { text.count >= 2 }

    /// Servers search for one piece of text; with several words the longest narrows most, and the answer is filtered here.
    public var serverWord: String? {
        guard rawWords.count > 1 else { return nil }
        return rawWords.max { $0.count < $1.count }
    }

    /// 0 the whole text at the start, 1 the whole text inside, 2 every word somewhere, nil none.
    public func rank(_ candidate: String) -> Int? {
        guard !words.isEmpty else { return nil }
        let haystack = Self.fold(candidate)
        if haystack.hasPrefix(folded) { return 0 }
        if haystack.contains(folded) { return 1 }
        return words.allSatisfy(haystack.contains) ? 2 : nil
    }

    /// Every word in one of the fields, such as title, artist and album.
    public func coversAll(_ fields: [String]) -> Bool {
        guard !words.isEmpty else { return false }
        let haystack = fields.map(Self.fold).joined(separator: " ")
        return words.allSatisfy(haystack.contains)
    }

    /// Items whose name, artists and album hold every word.
    public func filter(_ items: [MediaItem]) -> [MediaItem] {
        items.filter { coversAll([$0.name] + $0.artists.map(\.name) + [$0.album?.name ?? ""] + $0.authors) }
    }

    /// Lower case without accents; ä, ae and a become one, as do ß and ss.
    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE"))
            .replacingOccurrences(of: "ae", with: "a")
            .replacingOccurrences(of: "oe", with: "o")
            .replacingOccurrences(of: "ue", with: "u")
    }

    private static func separates(_ character: Character) -> Bool {
        character.isWhitespace || (character.isPunctuation && character != "?" && character != "!" && character != "'")
    }
}
