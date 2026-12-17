import Foundation

/// What the widget shows: the app writes it, the widget and its intents read and update it.
public struct NowPlayingSnapshot: Codable, Sendable, Equatable {
    public var playerId: String
    public var queueId: String
    public var playerName: String
    public var title: String?
    public var subtitle: String?
    public var state: PlaybackState
    public var elapsed: Double
    public var duration: Double?
    public var artwork: Data?
    public var updatedAt: Date

    public init(
        playerId: String, queueId: String, playerName: String, title: String?, subtitle: String?,
        state: PlaybackState, elapsed: Double = 0, duration: Double? = nil, artwork: Data? = nil, updatedAt: Date = .now
    ) {
        self.playerId = playerId
        self.queueId = queueId
        self.playerName = playerName
        self.title = title
        self.subtitle = subtitle
        self.state = state
        self.elapsed = elapsed
        self.duration = duration
        self.artwork = artwork
        self.updatedAt = updatedAt
    }

    private static var fileURL: URL { AppGroup.containerURL.appending(path: "now-playing.json") }

    /// The last saved state.
    public static func load() -> NowPlayingSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
    }

    /// Saves the state for the widget.
    public func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    /// Removes the saved state.
    public static func remove() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Whether the content differs in a way the widget shows; the position alone does not count.
    public func differsVisibly(from other: NowPlayingSnapshot?) -> Bool {
        guard let other else { return true }
        return playerId != other.playerId || title != other.title || subtitle != other.subtitle
            || state != other.state || playerName != other.playerName || (artwork == nil) != (other.artwork == nil)
            || duration != other.duration || abs(position(at: updatedAt) - other.position(at: updatedAt)) > 3
    }

    /// Where playback stands at a moment, running on while it plays.
    public func position(at date: Date) -> Double {
        guard state == .playing else { return elapsed }
        let position = elapsed + date.timeIntervalSince(updatedAt)
        return duration.map { min(position, $0) } ?? position
    }

    /// When the item would have begun, for a bar that runs on by itself.
    public var startedAt: Date { updatedAt.addingTimeInterval(-elapsed) }
}
