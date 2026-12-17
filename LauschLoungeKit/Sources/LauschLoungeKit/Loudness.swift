import Foundation

/// Evens out loudness with the gain the server measured.
public enum Loudness {
    /// The player's volume for a track; an album keeps its own balance with the album's gain. Never louder than the file.
    public static func volume(gain: Double?, albumGain: Double?, album: Bool) -> Float {
        guard let decibels = album ? albumGain ?? gain : gain ?? albumGain else { return 1 }
        return Float(min(1, pow(10, decibels / 20)))
    }
}
