import Foundation

/// When a book or episode counts as heard although the very end did not play, for credits and outros.
public enum FinishRule {
    /// Seconds before the end the listener can choose; 0 waits for the end itself.
    public static let choices: [Int] = [0, 30, 60, 120, 300]

    /// Whether the playing moment lies within the chosen stretch before the end; the end itself is reported by the player.
    public static func isFinished(position: Double, duration: Double, leeway: Double) -> Bool {
        guard leeway > 0, duration >= leeway * 2 else { return false }
        return duration - position <= leeway
    }
}
