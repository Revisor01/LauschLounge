import Foundation

/// Finds audiobooks in the stored shelf, without asking the server.
public enum BookSearch {
    /// Titles starting with the query first, then containing it, then holding every word; then series, then authors and narrators.
    public static func matches(_ query: String, in books: [MediaItem], series: [AudiobookSeries], limit: Int = 50) -> [MediaItem] {
        let query = SearchQuery(query)
        guard query.isUsable else { return [] }
        var seriesOf: [String: String] = [:]
        for entry in series { for book in entry.books { seriesOf[book.uri] = entry.name } }
        func rank(_ book: MediaItem) -> Int? {
            if let rank = query.rank(book.name) { return rank }
            let series = seriesOf[book.uri] ?? ""
            if query.rank(series) != nil || query.coversAll([book.name, series]) { return 3 }
            if query.coversAll([book.name, series] + book.authors + book.narrators) { return 4 }
            return nil
        }
        let ranked = books.enumerated().compactMap { entry in rank(entry.element).map { (rank: $0, order: entry.offset, book: entry.element) } }
        return ranked.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }.prefix(limit).map(\.book)
    }
}
