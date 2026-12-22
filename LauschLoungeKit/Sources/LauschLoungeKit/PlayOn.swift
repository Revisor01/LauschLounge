import Foundation

/// What plays on after a started episode or book: the rest of its show or series, as the list shows it.
public enum PlayOn {
    public static let limit = 50
    public static let key = "playback.playOn"

    public static func following(_ item: MediaItem, in list: [MediaItem], isFinished: (MediaItem) -> Bool) -> [MediaItem] {
        guard let index = list.firstIndex(where: { $0.uri == item.uri }) else { return [] }
        var result: [MediaItem] = []
        for next in list[(index + 1)...] where !isFinished(next) {
            result.append(next)
            if result.count == limit { break }
        }
        return result
    }

    /// Die Bände nach einem Buch in seiner Reihe; ein Buch ohne Reihe spielt für sich.
    public static func following(_ book: MediaItem, in series: [AudiobookSeries], isFinished: (MediaItem) -> Bool) -> [MediaItem] {
        guard let own = series.first(where: { $0.books.contains { $0.uri == book.uri } }) else { return [] }
        return following(book, in: own.books, isFinished: isFinished)
    }
}
