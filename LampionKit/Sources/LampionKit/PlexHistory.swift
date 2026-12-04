import Foundation

public extension Plex {
    /// One track played to the end on some device, as the server recorded it.
    struct Play: Codable, Sendable, Equatable {
        public let ratingKey: String
        public let title: String
        public let viewedAt: Date
        public let deviceID: Int

        public init(ratingKey: String, title: String, viewedAt: Date, deviceID: Int) {
            self.ratingKey = ratingKey
            self.title = title
            self.viewedAt = viewedAt
            self.deviceID = deviceID
        }
    }

    /// Plays one after another on the same device, such as an album heard in one go.
    struct Listening: Sendable, Equatable {
        public let deviceID: Int
        public let started: Date
        public let ended: Date
        /// Titles in the order played.
        public let titles: [String]
    }

    struct Device: Codable, Sendable, Equatable {
        public let id: Int
        public let name: String
        public let clientIdentifier: String
    }

    static func plays(from data: Data) throws -> [Play] {
        let dto = try JSONDecoder().decode(HistoryDTO.self, from: data)
        return (dto.MediaContainer.Metadata ?? []).compactMap(\.value).compactMap { raw in
            guard let viewed = raw.viewedAt else { return nil }
            return Play(ratingKey: raw.ratingKey, title: raw.title ?? "", viewedAt: Date(timeIntervalSince1970: viewed), deviceID: raw.deviceID ?? 0)
        }
        .sorted { $0.viewedAt > $1.viewedAt }
    }

    static func devices(from data: Data) throws -> [Device] {
        let dto = try JSONDecoder().decode(DevicesDTO.self, from: data)
        return (dto.MediaContainer.Device ?? []).compactMap(\.value).map {
            Device(id: $0.id, name: $0.name ?? "", clientIdentifier: $0.clientIdentifier ?? "")
        }
    }
}

public extension [Plex.Play] {
    /// Plays grouped into listenings: same device and less than `gap` apart. Newest first.
    func listenings(gap: TimeInterval = 30 * 60) -> [Plex.Listening] {
        var result: [Plex.Listening] = []
        var current: [Plex.Play] = []
        func close() {
            guard let first = current.first, let last = current.last else { return }
            result.append(Plex.Listening(deviceID: first.deviceID, started: first.viewedAt, ended: last.viewedAt, titles: current.map(\.title)))
            current = []
        }
        for play in sorted(by: { $0.viewedAt < $1.viewedAt }) {
            if let last = current.last, last.deviceID != play.deviceID || play.viewedAt.timeIntervalSince(last.viewedAt) > gap { close() }
            current.append(play)
        }
        close()
        return result.reversed()
    }
}

public extension PlexMusicClient {
    /// Every play of a track, or of the tracks of an album or artist, on any device; newest first.
    func plays(of ratingKey: String, size: Int = 200) async throws -> [Plex.Play] {
        try Plex.plays(from: try await load("/status/sessions/history/all", ["metadataItemID": ratingKey, "sort": "viewedAt:desc"], start: 0, size: size))
    }

    func devices() async throws -> [Plex.Device] {
        try Plex.devices(from: try await load("/devices"))
    }
}

private struct HistoryDTO: Decodable {
    struct Container: Decodable { let Metadata: [Lossy<RawPlay>]? }
    let MediaContainer: Container
}

private struct RawPlay: Decodable {
    let ratingKey: String
    let title: String?
    let viewedAt: Double?
    let deviceID: Int?

    enum CodingKeys: String, CodingKey { case ratingKey, title, viewedAt, deviceID }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ratingKey = try c.decodeLenientString(forKey: .ratingKey)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        viewedAt = try? c.decodeIfPresent(Double.self, forKey: .viewedAt)
        deviceID = try? c.decodeIfPresent(Int.self, forKey: .deviceID)
    }
}

private struct DevicesDTO: Decodable {
    struct Container: Decodable { let Device: [Lossy<RawDevice>]? }
    let MediaContainer: Container
}

private struct RawDevice: Decodable {
    let id: Int
    let name: String?
    let clientIdentifier: String?
}
