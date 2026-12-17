import Foundation

/// Which episodes of a show appeared since the last look, measured by release date rather than by id, which feeds change.
public enum NewEpisodes {
    /// A feed that suddenly lists its archive does not flood the lock screen.
    public static let most = 3

    /// The episodes released after `mark`, newest first, and the mark for next time; the first look only sets the mark.
    public static func since(_ mark: Date?, in episodes: [MediaItem]) -> (fresh: [MediaItem], mark: Date?) {
        let dated = episodes.compactMap { episode in episode.released.map { (episode, $0) } }
        let newest = dated.map(\.1).max()
        guard let mark else { return ([], newest) }
        let fresh = dated.filter { $0.1 > mark }.sorted { $0.1 > $1.1 }.map(\.0)
        return (Array(fresh.prefix(most)), max(mark, newest ?? mark))
    }
}
