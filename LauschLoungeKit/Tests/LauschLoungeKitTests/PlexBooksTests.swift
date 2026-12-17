import Foundation
import Testing
@testable import LauschLoungeKit

// Antworten am 05.12.2026 aus einer Plex-Musikbibliothek mitgeschnitten, gekürzt; Hörstände und Kapitel für die Tests gesetzt.
@Suite("Plex-Hörbücher")
struct PlexBooksTests {
    private let client = PlexMusicClient(base: URL(string: "https://192.0.2.30:32400")!, token: "tok-2", clientId: "dev-2")

    private func shelf() throws -> BookShelf {
        try Plex.bookShelf(albums: Plex.bookAlbums(from: fixture("plex_book_albums")), tracks: Plex.bookTracks(from: fixture("plex_book_tracks")))
    }

    private func book(_ key: String) throws -> AudiobookshelfClient.Book {
        try #require(try shelf().books.first { $0.item.itemId == key })
    }

    // Ein Album ist ein Buch, seine Titel sind die Dateien in Reihenfolge.
    @Test func albumsAreBooks() throws {
        let books = try shelf().books
        #expect(books.map(\.item.itemId) == ["115904", "115917", "115463"])
        let kissen = try book("115463")
        #expect(kissen.item.name == "Von Monsterstreiks und Kissenschlachten. Kinderlieder")
        #expect(kissen.item.uri == "plex://audiobook/115463")
        #expect(kissen.item.mediaType == .audiobook)
        #expect(kissen.item.authors == ["3Berlin"])
        #expect(kissen.item.year == 2022)
        #expect(kissen.item.details.genres == ["Kinder/Pop"])
        #expect(kissen.item.details.added == Date(timeIntervalSince1970: 1_675_538_836))
        #expect(kissen.item.images.first?.path == "/library/metadata/115463/thumb/1675540308")
        #expect(kissen.item.duration == 197.844 + 190.645)
        #expect(kissen.audioFiles.map(\.ino) == ["115464", "115465"])
        #expect(kissen.audioFiles.map(\.url) == ["/library/parts/114255/1675538836/file.m4a", "/library/parts/114256/1675538836/file.m4a"])
        #expect(kissen.audioFiles.map(\.ext) == ["m4a", "m4a"])
        #expect(kissen.item.details.bytes == Int64(3_709_619 + 3_593_203))
    }

    // Wer mindestens zwei Bücher hat, ist eine Reihe; die Bücher stehen nach Jahr.
    @Test func authorsWithSeveralBooksAreSeries() throws {
        let series = try shelf().series
        #expect(series.map(\.name) == ["3Berlin"])
        #expect(series[0].id == "plex-series-115462")
        #expect(series[0].books.map(\.itemId) == ["115917", "115463"])
    }

    @Test func positionsFromTheServer() throws {
        let progress = try shelf().progress
        // Erster Titel gehört, im zweiten 30 Sekunden weit.
        #expect(progress["plex://audiobook/115463"] == BookProgress(seconds: 197.844 + 30, finished: false, lastPlayed: Date(timeIntervalSince1970: 1_764_612_600)))
        #expect(progress["plex://audiobook/115904"]?.finished == true)
        #expect(progress["plex://audiobook/115917"] == BookProgress(seconds: 0, finished: false, lastPlayed: nil))
        #expect(try book("115463").item.resumePositionMs == 227_844)
    }

    @Test func eachTrackIsAChapter() throws {
        let chapters = try book("115463").item.details.chapters
        #expect(chapters.map(\.name) == ["Werft die Kissen in die Luft", "Ab in die Falle"])
        #expect(chapters.map(\.start) == [0, 197.844])
        #expect(chapters.map(\.end) == [197.844, 197.844 + 190.645])
    }

    // Ein Buch in einer Datei holt seine Kapitel aus der Datei.
    @Test func chaptersOfOneFile() throws {
        let single = try Plex.withChapters(try book("115904"), from: fixture("plex_book_chapters"))
        #expect(single.item.details.chapters.map(\.name) == ["Anfang", "Mitte", "Schluss"])
        #expect(single.item.details.chapters.map(\.start) == [0, 61, 150.5])
        #expect(single.item.details.chapters.last?.end == 239.089)
    }

    @Test func oneFileWithoutChaptersKeepsItsTrack() throws {
        let data = Data(#"{"MediaContainer":{"Metadata":[{"ratingKey":"115914","title":"Hip Hip Hula Hoop","duration":239089}]}}"#.utf8)
        let single = try Plex.withChapters(try book("115904"), from: data)
        #expect(single.item.details.chapters.map(\.name) == ["Hip Hip Hula Hoop"])
    }

    @Test func positionGoesToItsTrack() throws {
        let request = try #require(client.progressRequests(try book("115463"), seconds: 200, finished: false).first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path() == "/:/progress")
        #expect(request.url?.query() == "identifier=com.plexapp.plugins.library&key=115465&state=stopped&time=2156")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "tok-2")
    }

    @Test func finishedMarksEveryTrack() throws {
        let requests = client.progressRequests(try book("115463"), seconds: 0, finished: true)
        #expect(requests.compactMap { $0.url?.path() } == ["/:/scrobble", "/:/scrobble"])
        #expect(requests.compactMap { $0.url?.query() } == ["identifier=com.plexapp.plugins.library&key=115464", "identifier=com.plexapp.plugins.library&key=115465"])
    }

    @Test func startingOverUnmarksEveryTrack() throws {
        let requests = client.discardRequests(try book("115463"))
        #expect(requests.compactMap { $0.url?.path() } == ["/:/unscrobble", "/:/unscrobble"])
        #expect(requests.compactMap { $0.url?.query() } == ["identifier=com.plexapp.plugins.library&key=115464", "identifier=com.plexapp.plugins.library&key=115465"])
    }

    @Test func filesStreamUntouched() throws {
        let file = try book("115463").audioFiles[1]
        #expect(client.bookFileURL(file)?.absoluteString == "https://192.0.2.30:32400/library/parts/114256/1675538836/file.m4a?X-Plex-Token=tok-2")
    }

    // Gespeicherte Bücher von Audiobookshelf kennen keine Adresse und lesen sich weiter.
    @Test func storedFilesWithoutAddressStillRead() throws {
        let data = Data(#"{"ino":"1","index":0,"duration":5,"metadata":{"ext":".mp3","size":10}}"#.utf8)
        let file = try JSONDecoder().decode(AudiobookshelfClient.AudioFile.self, from: data)
        #expect(file.url == nil)
        let again = try JSONDecoder().decode(AudiobookshelfClient.AudioFile.self, from: JSONEncoder().encode(try book("115463").audioFiles[0]))
        #expect(again.url == "/library/parts/114255/1675538836/file.m4a")
    }
}
