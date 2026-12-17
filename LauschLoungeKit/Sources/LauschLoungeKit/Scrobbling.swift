import Foundation

/// When a track counts as heard, by the rule of Last.fm that ListenBrainz and the Subsonic servers follow too.
public enum ScrobbleRule {
    /// Longer than 30 seconds, and heard for half of it or four minutes, whichever comes first.
    public static func counts(duration: Double?, heard: TimeInterval) -> Bool {
        guard let duration, duration > 30 else { return false }
        return heard >= min(duration / 2, 240)
    }
}
