import Foundation
import LauschLoungeKit

/// A media server whose books the shelf shows next to Audiobookshelf's; each keeps positions on its own files.
@MainActor
protocol BookServer: AnyObject {
    var provider: String { get }
    var isOn: Bool { get }
    /// Every book of the server; nil when it has no book library.
    func shelf() async throws -> BookShelf?
    /// Whether details are fetched for all books at once or only when a book is opened.
    var detailsInBulk: Bool { get }
    func needsDetails(_ book: AudiobookshelfClient.Book) -> Bool
    func detailed(_ books: [AudiobookshelfClient.Book]) async throws -> [AudiobookshelfClient.Book]
    func fileURLs(_ files: [AudiobookshelfClient.AudioFile]) async throws -> [URL]
    func saveProgress(of book: AudiobookshelfClient.Book, seconds: Double, finished: Bool) async throws
    func discardProgress(of book: AudiobookshelfClient.Book) async throws
}

@MainActor
final class JellyfinBooks: BookServer {
    private let link: JellyfinLink
    /// With Audiobookshelf connected they start off, so books do not show twice.
    private let otherShelf: () -> Bool

    init(link: JellyfinLink, otherShelf: @escaping () -> Bool) {
        self.link = link
        self.otherShelf = otherShelf
    }

    let provider = Jellyfin.provider
    var isOn: Bool { link.isConnected && (link.audiobooks ?? !otherShelf()) }
    let detailsInBulk = true

    func shelf() async throws -> BookShelf? {
        try await link.requireClient().bookShelf()
    }

    func needsDetails(_ book: AudiobookshelfClient.Book) -> Bool {
        book.audioFiles.contains { $0.ext.isEmpty }
    }

    func detailed(_ books: [AudiobookshelfClient.Book]) async throws -> [AudiobookshelfClient.Book] {
        try await link.requireClient().detailed(books)
    }

    func fileURLs(_ files: [AudiobookshelfClient.AudioFile]) async throws -> [URL] {
        let client = try link.requireClient()
        return try files.map { guard let url = client.bookFileURL($0.ino) else { throw MediaError.unavailable }; return url }
    }

    func saveProgress(of book: AudiobookshelfClient.Book, seconds: Double, finished: Bool) async throws {
        try await link.requireClient().saveProgress(of: book, seconds: seconds, finished: finished)
    }

    func discardProgress(of book: AudiobookshelfClient.Book) async throws {
        try await link.requireClient().discardProgress(of: book)
    }
}

@MainActor
final class PlexBooks: BookServer {
    private let link: PlexLink
    private let store: PlexMusicStore
    /// Books in one file get their chapters once per launch, when opened.
    private var asked: Set<String> = []

    init(link: PlexLink, store: PlexMusicStore) {
        self.link = link
        self.store = store
    }

    let provider = "plex"
    var isOn: Bool { link.isSignedIn && !store.bookLibraries.isEmpty }
    let detailsInBulk = false

    func shelf() async throws -> BookShelf? {
        let sections = store.bookLibraries
        guard !sections.isEmpty else { return nil }
        let client = try await link.musicClient()
        var shelves: [BookShelf] = []
        for section in sections { shelves.append(try await client.bookShelf(section: section)) }
        return .merged(shelves)
    }

    func needsDetails(_ book: AudiobookshelfClient.Book) -> Bool {
        book.audioFiles.count == 1 && !asked.contains(book.item.uri)
    }

    func detailed(_ books: [AudiobookshelfClient.Book]) async throws -> [AudiobookshelfClient.Book] {
        let client = try await link.musicClient()
        var found: [AudiobookshelfClient.Book] = []
        for book in books {
            found.append(try await client.withChapters(book))
            asked.insert(book.item.uri)
        }
        return found
    }

    func fileURLs(_ files: [AudiobookshelfClient.AudioFile]) async throws -> [URL] {
        let client = try await link.musicClient()
        return try files.map { guard let url = client.bookFileURL($0) else { throw MediaError.unavailable }; return url }
    }

    func saveProgress(of book: AudiobookshelfClient.Book, seconds: Double, finished: Bool) async throws {
        try await link.musicClient().saveProgress(of: book, seconds: seconds, finished: finished)
    }

    func discardProgress(of book: AudiobookshelfClient.Book) async throws {
        try await link.musicClient().discardProgress(of: book)
    }
}
