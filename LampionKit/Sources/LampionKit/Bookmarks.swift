import Foundation

/// A marked second in a book or episode, with a note.
public struct Bookmark: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Whole seconds, as Audiobookshelf keeps them; it also tells two bookmarks of an item apart.
    public var time: Int
    public var note: String
    public var created: Date

    public var id: Int { time }

    public init(time: Int, note: String, created: Date = .now) {
        self.time = max(0, time)
        self.note = note
        self.created = created
    }
}

/// The bookmarks of all items, by item address, each list in playing order.
public struct Bookmarks: Codable, Sendable, Equatable {
    public private(set) var items: [String: [Bookmark]] = [:]

    public init(items: [String: [Bookmark]] = [:]) {
        for (uri, marks) in items { replace(uri, with: marks) }
    }

    public func of(_ uri: String) -> [Bookmark] { items[uri] ?? [] }

    /// A second taken already gets the new note instead of a second bookmark.
    public mutating func add(_ bookmark: Bookmark, to uri: String) {
        var marks = of(uri).filter { $0.time != bookmark.time }
        marks.append(bookmark)
        replace(uri, with: marks)
    }

    public mutating func remove(at time: Int, from uri: String) {
        replace(uri, with: of(uri).filter { $0.time != time })
    }

    public mutating func replace(_ uri: String, with marks: [Bookmark]) {
        items[uri] = marks.isEmpty ? nil : marks.sorted { $0.time < $1.time }
    }

    /// The note a new bookmark gets until the listener writes one: the chapter, or else the time.
    public static func suggestedNote(at seconds: Double, chapters: [Chapter]) -> String {
        if let chapter = chapters.last(where: { $0.start <= seconds }), !chapter.name.isEmpty { return chapter.name }
        return formatClock(seconds)
    }

    static func formatClock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: Audiobookshelf

extension AudiobookshelfClient {
    private struct BookmarkDTO: Codable {
        let libraryItemId: String?
        let title: String?
        let time: Double
        let createdAt: Double?
    }

    private struct UserBookmarks: Decodable {
        let bookmarks: [Lossy<BookmarkDTO>]?
    }

    /// The listener's bookmarks from `/api/me`, by book id.
    static func bookmarks(from data: Data) throws -> [String: [Bookmark]] {
        let user = try JSONDecoder().decode(UserBookmarks.self, from: data)
        var result: [String: [Bookmark]] = [:]
        for dto in (user.bookmarks ?? []).compactMap(\.value) {
            guard let id = dto.libraryItemId else { continue }
            let created = dto.createdAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast
            result[id, default: []].append(Bookmark(time: Int(dto.time), note: dto.title ?? "", created: created))
        }
        return result.mapValues { $0.sorted { $0.time < $1.time } }
    }

    /// POST makes a bookmark, PATCH changes the note of the one at that second.
    func bookmarkRequest(itemId: String, bookmark: Bookmark, isNew: Bool) -> URLRequest {
        var request = request(path: "/api/me/item/\(itemId)/bookmark")
        request.httpMethod = isNew ? "POST" : "PATCH"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        struct Body: Encodable { let time: Int; let title: String }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try? encoder.encode(Body(time: bookmark.time, title: bookmark.note))
        return request
    }

    func removeBookmarkRequest(itemId: String, time: Int) -> URLRequest {
        var request = request(path: "/api/me/item/\(itemId)/bookmark/\(time)")
        request.httpMethod = "DELETE"
        return request
    }

    public func bookmarks(of itemId: String) async throws -> [Bookmark] {
        let (data, response) = try await session.data(for: request(path: "/api/me"))
        try Self.check(response)
        return try Self.bookmarks(from: data)[itemId] ?? []
    }

    public func save(_ bookmark: Bookmark, in itemId: String, isNew: Bool) async throws {
        let (_, response) = try await session.data(for: bookmarkRequest(itemId: itemId, bookmark: bookmark, isNew: isNew))
        try Self.check(response)
    }

    public func removeBookmark(at time: Int, in itemId: String) async throws {
        let (_, response) = try await session.data(for: removeBookmarkRequest(itemId: itemId, time: time))
        try Self.check(response)
    }
}

// MARK: iCloud

public extension CloudState {
    /// The key of a shared bookmark: the second, then the item address.
    static func bookmarkKey(_ uri: String, time: Int) -> String { "\(time)|\(uri)" }

    static func bookmarkParts(_ key: String) -> (uri: String, time: Int)? {
        guard let bar = key.firstIndex(of: "|"), let time = Int(key[..<bar]) else { return nil }
        return (String(key[key.index(after: bar)...]), time)
    }

    /// The shared bookmarks by item; removed ones are left out.
    var bookmarkLists: [String: [Bookmark]] {
        var result: [String: [Bookmark]] = [:]
        for (key, entry) in bookmarks {
            guard let mark = entry.value, let parts = Self.bookmarkParts(key) else { continue }
            result[parts.uri, default: []].append(mark)
        }
        return result.mapValues { $0.sorted { $0.time < $1.time } }
    }
}
