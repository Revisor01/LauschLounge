import Foundation

/// Marks the best-known tracks of an album, as Plexamp does with its flame.
public enum Popularity {
    public static let marked = 3
    /// Below this share of the leader a track is not called popular, even in the top three.
    public static let share = 0.3

    public static func popular(_ tracks: [MediaItem]) -> Set<String> {
        let counted = tracks.compactMap { track in track.details.popularity.flatMap { $0 > 0 ? (track.uri, $0) : nil } }
        guard counted.count > 1, let top = counted.map(\.1).max() else { return [] }
        let ranked = counted.sorted { $0.1 > $1.1 }.prefix(marked)
        return Set(ranked.filter { Double($0.1) >= Double(top) * share }.map(\.0))
    }
}
