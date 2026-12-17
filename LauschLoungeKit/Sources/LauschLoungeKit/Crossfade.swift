import Foundation

/// When one track fades into the next, and how loud each is meanwhile.
public enum Crossfade {
    public static let key = "music.crossfade"
    public static let choices = [0, 2, 4, 6, 8, 10, 12]

    /// Music only, and not within an album, whose tracks often run into each other.
    public static func applies(seconds: Double, current: MediaItem, next: MediaItem, duration: Double?) -> Bool {
        guard seconds > 0, current.mediaType == .track, next.mediaType == .track, let duration, duration > seconds * 3 else { return false }
        if let album = current.album?.uri, album == next.album?.uri { return false }
        return true
    }

    /// Equal power, so the middle of the fade is not quieter than either end.
    public static func volumes(progress: Double) -> (out: Float, in: Float) {
        let share = min(max(progress, 0), 1)
        return (Float(cos(share * .pi / 2)), Float(sin(share * .pi / 2)))
    }
}
