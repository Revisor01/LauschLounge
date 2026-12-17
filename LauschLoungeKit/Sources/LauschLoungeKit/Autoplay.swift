import Foundation

/// Chooses what plays on after the queue ends, from tracks that sound alike.
public enum Autoplay {
    public static let batch = 10
    static let perArtist = 2

    public static func pick(_ candidates: [MediaItem], after seed: MediaItem, excluding queued: Set<String>, limit: Int = batch) -> [MediaItem] {
        var seen = Set<String>()
        var artists: [String: Int] = [:]
        var picked: [MediaItem] = []
        for track in candidates where picked.count < limit {
            guard !queued.contains(track.uri), track.uri != seed.uri else { continue }
            if let album = seed.album?.uri, track.album?.uri == album { continue }
            let artist = track.artists.first?.name.lowercased() ?? ""
            guard seen.insert("\(track.name.lowercased())|\(artist)").inserted, artists[artist, default: 0] < perArtist else { continue }
            artists[artist, default: 0] += 1
            picked.append(track)
        }
        return picked
    }
}
