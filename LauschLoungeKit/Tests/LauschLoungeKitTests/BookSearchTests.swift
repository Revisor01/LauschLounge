import Foundation
import Testing
@testable import LauschLoungeKit

struct BookSearchTests {
    func book(_ id: String, _ name: String, authors: [String] = [], narrators: [String] = []) -> MediaItem {
        MediaItem(itemId: id, provider: "abs", name: name, uri: "abs://audiobook/\(id)", mediaType: .audiobook, authors: authors, narrators: narrators)
    }

    @Test func titleBeforeSeriesBeforePeople() {
        let books = [
            book("a", "Die trügerische Spur", authors: ["Bibi Autorin"]),
            book("b", "Der verhexte Eulenstaub"),
            book("c", "Bibi und das Pony"),
            book("d", "Ein Abenteuer mit Bibi"),
            book("e", "Hexenzauber", narrators: ["Susanna Bibikova"]),
        ]
        let series = [AudiobookSeries(id: "s", name: "Bibi Blocksberg", books: [books[1]])]
        let found = BookSearch.matches("bibi", in: books, series: series)
        #expect(found.map(\.itemId) == ["c", "d", "b", "a", "e"])
    }

    @Test func ignoresCaseAndDiacriticsAndShortQueries() {
        let books = [book("a", "Märchen aus aller Welt")]
        #expect(BookSearch.matches("MARCHEN", in: books, series: []).map(\.itemId) == ["a"])
        #expect(BookSearch.matches(" m ", in: books, series: []).isEmpty)
    }
}
