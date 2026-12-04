import Foundation

/// Finds audiobooks in the stored shelf, without asking the server.
public enum BookSearch {
    /// Titles starting with the query first, then titles containing it, then books of a matching series, then authors and narrators.
    public static func matches(_ query: String, in books: [MediaItem], series: [AudiobookSeries], limit: Int = 50) -> [MediaItem] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        func starts(_ text: String) -> Bool { text.range(of: needle, options: options.union(.anchored)) != nil }
        func contains(_ text: String) -> Bool { text.range(of: needle, options: options) != nil }
        let inSeries = Set(series.filter { contains($0.name) }.flatMap(\.books).map(\.uri))
        func rank(_ book: MediaItem) -> Int? {
            if starts(book.name) { return 0 }
            if contains(book.name) { return 1 }
            if inSeries.contains(book.uri) { return 2 }
            if (book.authors + book.narrators).contains(where: contains) { return 3 }
            return nil
        }
        let ranked = books.enumerated().compactMap { entry in rank(entry.element).map { (rank: $0, order: entry.offset, book: entry.element) } }
        return ranked.sorted { ($0.rank, $0.order) < ($1.rank, $1.order) }.prefix(limit).map(\.book)
    }
}
