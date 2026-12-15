import Foundation

public extension AudiobookshelfClient {
    /// One listening on another player, as Audiobookshelf recorded it; this app sends positions, not sessions.
    struct Session: Codable, Sendable, Equatable {
        public let id: String
        public let libraryItemId: String
        public let title: String
        public let author: String
        public let startedAt: Date
        public let updatedAt: Date
        /// Seconds actually listened in this session.
        public let listened: Double

        public var heard: ListeningHistory.Heard {
            let provider = AudiobookshelfClient.provider
            let item = MediaItem(
                itemId: libraryItemId, provider: provider, name: title, uri: "\(provider)://audiobook/\(libraryItemId)",
                mediaType: .audiobook,
                images: [MediaImage(type: "thumb", path: AudiobookshelfClient.coverPath(itemId: libraryItemId), provider: provider)],
                authors: author.isEmpty ? [] : [author]
            )
            return ListeningHistory.Heard(item: item, started: startedAt, ended: updatedAt)
        }
    }

    func listeningSessionsRequest(page: Int, perPage: Int) -> URLRequest {
        request(path: "/api/me/listening-sessions", query: ["itemsPerPage": "\(perPage)", "page": "\(page)"])
    }

    /// Book sessions of one page, and how many pages there are; podcast episodes are left out.
    static func sessions(from data: Data) throws -> (sessions: [Session], pages: Int) {
        let dto = try JSONDecoder().decode(SessionPageDTO.self, from: data)
        let sessions = dto.sessions.compactMap(\.value).compactMap { s -> Session? in
            guard s.mediaType == "book", s.episodeId == nil, let started = s.startedAt, let updated = s.updatedAt else { return nil }
            return Session(
                id: s.id, libraryItemId: s.libraryItemId, title: s.displayTitle ?? "", author: s.displayAuthor ?? "",
                startedAt: Date(timeIntervalSince1970: started / 1000), updatedAt: Date(timeIntervalSince1970: updated / 1000),
                listened: max(0, s.timeListening ?? 0)
            )
        }
        return (sessions, dto.numPages ?? 1)
    }

    /// The newest sessions, up to `limit`.
    func listeningSessions(limit: Int = 1000, perPage: Int = 200) async throws -> [Session] {
        var result: [Session] = []
        var page = 0
        while result.count < limit {
            let (data, response) = try await session.data(for: listeningSessionsRequest(page: page, perPage: perPage))
            try Self.check(response)
            let next = try Self.sessions(from: data)
            result += next.sessions
            page += 1
            guard page < next.pages else { break }
        }
        return Array(result.prefix(limit))
    }
}

private struct SessionPageDTO: Decodable {
    let sessions: [Lossy<SessionDTO>]
    let numPages: Int?
}

private struct SessionDTO: Decodable {
    let id: String
    let libraryItemId: String
    let episodeId: String?
    let mediaType: String?
    let displayTitle: String?
    let displayAuthor: String?
    let startedAt: Double?
    let updatedAt: Double?
    let timeListening: Double?
}

public extension [AudiobookshelfClient.Session] {
    /// Library item ids by time listened, most first; items under `minimum` seconds stay out.
    func mostHeard(minimum: Double = 600) -> [(itemId: String, seconds: Double)] {
        Dictionary(grouping: self, by: \.libraryItemId)
            .map { (itemId: $0.key, seconds: $0.value.reduce(0) { $0 + $1.listened }) }
            .filter { $0.seconds >= minimum }
            .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.itemId < $1.itemId }
    }
}

public extension AudiobookshelfClient {
    /// Time heard on other players, by day as the server counts days, and in all.
    struct ListeningStats: Codable, Sendable, Equatable {
        public let total: Double
        public let days: [String: Double]

        public init(total: Double, days: [String: Double]) {
            self.total = total
            self.days = days
        }
    }

    var listeningStatsRequest: URLRequest { request(path: "/api/me/listening-stats") }

    static func listeningStats(from data: Data) throws -> ListeningStats {
        let dto = try JSONDecoder().decode(ListeningStatsDTO.self, from: data)
        return ListeningStats(total: max(0, dto.totalTime ?? 0), days: (dto.days ?? [:]).filter { $0.value > 0 })
    }

    func listeningStats() async throws -> ListeningStats {
        let (data, response) = try await session.data(for: listeningStatsRequest)
        try Self.check(response)
        return try Self.listeningStats(from: data)
    }
}

public extension AudiobookshelfClient.ListeningStats {
    /// These figures less this device's own seconds by day, which the server counts in as well.
    func without(_ own: [String: Double]) -> Self {
        let left = days.reduce(into: [String: Double]()) { result, day in
            let seconds = day.value - (own[day.key] ?? 0)
            if seconds > 0 { result[day.key] = seconds }
        }
        return Self(total: max(0, total - own.values.reduce(0, +)), days: left)
    }
}

private struct ListeningStatsDTO: Decodable {
    let totalTime: Double?
    let days: [String: Double]?
}
