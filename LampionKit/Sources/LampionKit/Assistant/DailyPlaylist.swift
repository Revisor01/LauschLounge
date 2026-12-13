import Foundation

/// The wish behind "Playlist for Today": new episodes with the music the person asked for in between.
public enum DailyPlaylist {
    public static func wish(music: String) -> String {
        let music = music.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = "Put together my playlist for today: the podcast episodes I have not heard yet, with music in between that fits "
        return music.isEmpty ? start + "what I have been listening to lately." : start + "this: " + music
    }
}
