import Foundation

/// When a book or episode counts as heard although the very end did not play, for credits and outros.
public enum FinishRule {
    /// The share of the whole, in percent, from which it counts as heard; 100 waits for the end itself.
    public static let choices: [Int] = [100, 99, 98, 95, 90]

    /// Whether playing has reached the chosen share; the end itself is reported by the player.
    public static func isFinished(position: Double, duration: Double, at percent: Int) -> Bool {
        guard percent > 0, percent < 100, duration > 0 else { return false }
        return position >= duration * Double(percent) / 100
    }
}
