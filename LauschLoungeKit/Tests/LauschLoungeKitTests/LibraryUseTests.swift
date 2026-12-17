import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Verwendung von Bibliotheken")
struct LibraryUseTests {
    // Ausgeschaltete Bibliotheken bleiben aus, die Hörbuch-Bibliothek bleibt Hörbücher, der Rest ist Musik.
    @Test func earlierChoicesCarryOver() {
        let uses = LibraryUse.migrated(hidden: ["4", "7"], audiobooks: "11")
        #expect(uses == ["4": .off, "7": .off, "11": .audiobooks])
    }

    @Test func nothingChosenIsAllMusic() {
        #expect(LibraryUse.migrated(hidden: [], audiobooks: nil).isEmpty)
    }

    // Wer die Hörbuch-Bibliothek zuvor ausgeschaltet hatte, bekommt sie als Hörbücher.
    @Test func audiobooksWinOverHidden() {
        #expect(LibraryUse.migrated(hidden: ["11"], audiobooks: "11") == ["11": .audiobooks])
    }

    @Test func storedAsWords() throws {
        let data = try JSONEncoder().encode(["11": LibraryUse.audiobooks])
        #expect(String(decoding: data, as: UTF8.self) == #"{"11":"audiobooks"}"#)
    }

    // Zwei Hörbuch-Bibliotheken ergeben ein Regal, nach Namen sortiert.
    @Test func shelvesMergeInNameOrder() throws {
        let shelf = try Plex.bookShelf(albums: Plex.bookAlbums(from: fixture("plex_book_albums")), tracks: Plex.bookTracks(from: fixture("plex_book_tracks")))
        let first = BookShelf(books: [shelf.books[2]], series: [], progress: [shelf.books[2].item.uri: shelf.progress[shelf.books[2].item.uri]!])
        let second = BookShelf(books: [shelf.books[0], shelf.books[1]], series: shelf.series, progress: shelf.progress.filter { $0.key != shelf.books[2].item.uri })
        let merged = BookShelf.merged([first, second])
        #expect(merged.books.map(\.item.itemId) == shelf.books.map(\.item.itemId))
        #expect(merged.series == shelf.series)
        #expect(merged.progress == shelf.progress)
    }
}
