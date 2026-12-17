import Foundation

/// What a music library of a media server is for: the music tab, the audiobook shelf or nothing.
public enum LibraryUse: String, Codable, Sendable, CaseIterable {
    case music, audiobooks, off

    /// The choices of earlier versions: libraries switched off, and at most one for audiobooks.
    public static func migrated(hidden: Set<String>, audiobooks: String?) -> [String: LibraryUse] {
        var uses = Dictionary(uniqueKeysWithValues: hidden.map { ($0, LibraryUse.off) })
        if let audiobooks { uses[audiobooks] = .audiobooks }
        return uses
    }
}
