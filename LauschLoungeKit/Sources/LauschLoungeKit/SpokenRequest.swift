import Foundation

/// What someone asked Siri to play, in the library's terms, and which of the found items answers it.
public struct SpokenRequest: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case any, music, song, album, artist, playlist, audiobook, podcast, episode, radio
    }

    public let kind: Kind
    public let name: String?
    public let artist: String?

    public init(kind: Kind = .any, name: String? = nil, artist: String? = nil) {
        self.kind = kind
        let name = Self.cleaned(name), artist = Self.cleaned(artist)
        // Siri files an artist asked for by name under the title as often as under the artist.
        let nameIsArtist = kind == .artist && artist == nil
        self.name = nameIsArtist ? nil : name
        self.artist = nameIsArtist ? name : artist
    }

    /// What the servers are searched for; nil when only a kind was asked for.
    public var searchText: String? { name ?? artist }

    /// „Play Listen Lounge“ without anything named goes on with what played last.
    public var resumes: Bool { kind == .any && name == nil && artist == nil }

    /// The item types that answer, the preferred first.
    public var types: [MediaType] {
        switch kind {
        case .any: [.audiobook, .album, .playlist, .podcast, .podcastEpisode, .track, .radio]
        case .music: [.album, .playlist, .track]
        case .song, .artist: [.track]
        case .album: [.album]
        case .playlist: [.playlist]
        case .audiobook: [.audiobook]
        case .podcast: [.podcast, .podcastEpisode]
        case .episode: [.podcastEpisode]
        case .radio: [.radio]
        }
    }

    /// The best match; for an artist alone every track of theirs; with nothing named the first candidate of the right type.
    public func pick(from candidates: [MediaItem], limit: Int = 50) -> [MediaItem] {
        var seen = Set<String>()
        let fitting = candidates.filter { types.contains($0.mediaType) && seen.insert($0.uri).inserted }
        let byArtist = artist.map { artist in fitting.filter { Self.isBy(artist, $0) } } ?? fitting
        guard let name else {
            if artist != nil, types.contains(.track) {
                let tracks = byArtist.filter { $0.mediaType == .track }
                if !tracks.isEmpty { return Array(tracks.prefix(limit)) }
            }
            return Array(byArtist.prefix(1))
        }
        // A misheard artist must not hide a title that was heard right.
        let pool = byArtist.isEmpty ? fitting : byArtist
        let query = SearchQuery(name)
        let scored = pool.enumerated().compactMap { index, item -> (score: Int, type: Int, index: Int, item: MediaItem)? in
            let score = query.rank(item.name) ?? (query.coversAll(Self.fields(of: item)) ? 3 : nil)
            return score.map { ($0, types.firstIndex(of: item.mediaType) ?? types.count, index, item) }
        }
        let best = scored.min { ($0.score, $0.type, $0.index) < ($1.score, $1.type, $1.index) }
        return best.map { [$0.item] } ?? []
    }

    private static func isBy(_ artist: String, _ item: MediaItem) -> Bool {
        SearchQuery(artist).coversAll(item.artists.map(\.name) + item.authors + [item.podcast?.name ?? ""])
    }

    private static func fields(of item: MediaItem) -> [String] {
        [item.name] + item.artists.map(\.name) + item.authors + [item.album?.name ?? "", item.podcast?.name ?? ""]
    }

    private static func cleaned(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
