import Foundation

/// The listening sessions this device keeps for Audiobookshelf until the server has them.
public struct SessionKeeper: Codable, Sendable, Equatable {
    /// What a session needs to know about its book.
    public struct Book: Sendable, Equatable {
        public let itemId: String
        public let libraryId: String?
        public let title: String
        public let author: String
        public let duration: Double

        public init(itemId: String, libraryId: String?, title: String, author: String, duration: Double) {
            self.itemId = itemId
            self.libraryId = libraryId
            self.title = title
            self.author = author
            self.duration = duration
        }
    }

    /// One session as the server takes it; the server knows it by its id and updates it on every upload.
    public struct Session: Codable, Sendable, Equatable {
        public let id: String
        public let libraryItemId: String
        public let libraryId: String?
        public let displayTitle: String
        public let displayAuthor: String
        public let duration: Double
        public let startTime: Double
        public var currentTime: Double
        public var timeListening: Double
        public let startedAt: Date
        public var updatedAt: Date
        /// The day of the last report as the server counts it, "2027-01-15".
        public var date: String
        public var dayOfWeek: String
    }

    private struct Own: Codable, Sendable, Equatable {
        let day: String
        let seconds: Double
        let updatedAt: Date
    }

    /// Unsent or still growing sessions, oldest first; the last one may go on.
    public private(set) var sessions: [Session] = []
    /// The state of each session when the server last took it.
    private var sent: [String: Date] = [:]
    /// Every session the server has from this device, so its time is not counted twice.
    private var own: [String: Own] = [:]
    /// Die eigene Zeit je Tag, wie sie in den zuletzt geholten Zahlen des Servers steckt; nil vor dem ersten Abruf.
    private var counted: [String: Double]?

    /// Within this gap the same book goes on in the same session, also after the app was restarted.
    static let sameListening: TimeInterval = 30 * 60
    static let ownLimit = 2_000

    public init() {}

    public var unsent: [Session] { sessions.filter { sent[$0.id] != $0.updatedAt } }

    public func isOwn(_ id: String) -> Bool { own[id] != nil || sessions.contains { $0.id == id } }

    /// This device's time on the server, by the day the server books it on.
    public var ownDays: [String: Double] {
        own.values.reduce(into: [:]) { $0[$1.day, default: 0] += $1.seconds }
    }

    /// Die Zahlen des Servers enthalten nur, was er bei ihrem Abruf hatte; später Gebuchtes darf nicht von ihnen abgehen.
    public var countedDays: [String: Double] { counted ?? ownDays }

    /// Hält fest, welche eigene Zeit in den eben geholten Zahlen des Servers steckt.
    public mutating func statsFetched(holding days: [String: Double]) {
        counted = days
    }

    /// Books `seconds` just heard, ending at `position` in the book now.
    public mutating func heard(_ seconds: Double, of book: Book, at position: Double, finished: Bool = false, now: Date = .now,
                               calendar: Calendar = .current, makeId: () -> String = { UUID().uuidString.lowercased() }) {
        guard seconds > 0 else { return }
        let (date, weekday) = Self.day(of: now, calendar: calendar)
        // Der Server übernimmt die Stelle der Sitzung; vor dem Ende nähme er „gehört“ wieder zurück.
        let place = finished && book.duration > 0 ? book.duration : position
        if var last = sessions.last, last.libraryItemId == book.itemId, now.timeIntervalSince(last.updatedAt) <= Self.sameListening {
            last.timeListening += seconds
            last.currentTime = place
            last.updatedAt = now
            last.date = date
            last.dayOfWeek = weekday
            sessions[sessions.count - 1] = last
            return
        }
        sessions.append(Session(
            id: makeId(), libraryItemId: book.itemId, libraryId: book.libraryId, displayTitle: book.title, displayAuthor: book.author,
            duration: book.duration, startTime: max(0, position - seconds), currentTime: place, timeListening: seconds,
            startedAt: now.addingTimeInterval(-seconds), updatedAt: now, date: date, dayOfWeek: weekday
        ))
    }

    /// Takes note of what the server accepted from `sentSessions`; finished sessions it has are dropped, refused ones as well.
    public mutating func synced(_ ids: Set<String>, refused: Set<String> = [], sent sentSessions: [Session]) {
        for session in sentSessions where ids.contains(session.id) {
            sent[session.id] = session.updatedAt
            own[session.id] = Own(day: session.date, seconds: session.timeListening, updatedAt: session.updatedAt)
        }
        let gone = refused.intersection(sentSessions.map(\.id))
        sessions.removeAll { gone.contains($0.id) }
        let lastId = sessions.last?.id
        sessions.removeAll { $0.id != lastId && sent[$0.id] == $0.updatedAt }
        let kept = Set(sessions.map(\.id))
        sent = sent.filter { kept.contains($0.key) }
        if own.count > Self.ownLimit {
            let newest = own.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(Self.ownLimit)
            own = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
    }

    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    static func day(of date: Date, calendar: Calendar) -> (date: String, weekday: String) {
        let weekday = calendar.component(.weekday, from: date)
        return (ListeningLog.key(for: date, calendar: calendar), weekdays[(weekday - 1) % 7])
    }
}

public extension AudiobookshelfClient {
    /// How this device introduces itself; the server lists its sessions under it.
    struct Device: Sendable, Equatable {
        public let id: String
        public let clientVersion: String
        public let model: String

        public init(id: String, clientVersion: String, model: String) {
            self.id = id
            self.clientVersion = clientVersion
            self.model = model
        }
    }

    /// Creates or updates sessions on the server, by their ids; the server also takes the position if it is newer than its own.
    func syncLocalSessionsRequest(_ sessions: [SessionKeeper.Session], device: Device) -> URLRequest {
        var request = request(path: "/api/session/local-all")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = LocalSessionsBody(
            sessions: sessions.map(LocalSessionDTO.init),
            deviceInfo: DeviceDTO(deviceId: device.id, clientName: "Lausch Lounge", clientVersion: device.clientVersion,
                                  manufacturer: "Apple", model: device.model)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try? encoder.encode(body)
        return request
    }

    static func syncedSessionIds(from data: Data) throws -> Set<String> {
        let dto = try JSONDecoder().decode(SyncResultsDTO.self, from: data)
        return Set(dto.results.filter { $0.success == true }.map(\.id))
    }

    /// Sitzungen, die der Server ausdrücklich ablehnt, etwa weil es das Buch nicht mehr gibt.
    static func refusedSessionIds(from data: Data) throws -> Set<String> {
        let dto = try JSONDecoder().decode(SyncResultsDTO.self, from: data)
        return Set(dto.results.filter { $0.success == false }.map(\.id))
    }

    /// The ids of the sessions the server took, and of those it turned down.
    func syncLocalSessions(_ sessions: [SessionKeeper.Session], device: Device) async throws -> (taken: Set<String>, refused: Set<String>) {
        let (data, response) = try await session.data(for: syncLocalSessionsRequest(sessions, device: device))
        try Self.check(response)
        return (try Self.syncedSessionIds(from: data), try Self.refusedSessionIds(from: data))
    }
}

private struct LocalSessionsBody: Encodable {
    let sessions: [LocalSessionDTO]
    let deviceInfo: DeviceDTO
}

private struct DeviceDTO: Encodable {
    let deviceId: String
    let clientName: String
    let clientVersion: String
    let manufacturer: String
    let model: String
}

private struct LocalSessionDTO: Encodable {
    let id: String
    let libraryItemId: String
    let libraryId: String?
    let mediaType = "book"
    let displayTitle: String
    let displayAuthor: String
    let duration: Double
    // The server's code for a session the device keeps itself.
    let playMethod = 3
    let mediaPlayer = "AVPlayer"
    let startTime: Double
    let currentTime: Double
    let timeListening: Double
    let startedAt: Double
    let updatedAt: Double
    let date: String
    let dayOfWeek: String

    init(_ session: SessionKeeper.Session) {
        id = session.id
        libraryItemId = session.libraryItemId
        libraryId = session.libraryId
        displayTitle = session.displayTitle
        displayAuthor = session.displayAuthor
        duration = session.duration
        startTime = session.startTime
        currentTime = session.currentTime
        timeListening = session.timeListening
        startedAt = (session.startedAt.timeIntervalSince1970 * 1000).rounded()
        updatedAt = (session.updatedAt.timeIntervalSince1970 * 1000).rounded()
        date = session.date
        dayOfWeek = session.dayOfWeek
    }
}

private struct SyncResultsDTO: Decodable {
    struct Result: Decodable {
        let id: String
        let success: Bool?
    }
    let results: [Result]
}
