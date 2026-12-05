import Foundation
import Testing
@testable import LampionKit

// Antworten am 05.12.2026 von einem Jellyfin 12.4 mit Hörbuch-Bibliothek mitgeschnitten, gekürzt; Hörstände für die Tests gesetzt.
@Suite("Jellyfin-Hörbücher")
struct JellyfinBooksTests {
    private let client = JellyfinClient(base: URL(string: "https://192.0.2.20")!, userId: "u1", token: "tok-1", deviceId: "dev-1")

    private func shelf() throws -> Jellyfin.BookShelf {
        let entries = try Jellyfin.bookEntries(from: fixture("jellyfin_audiobooks")).entries
        return Jellyfin.shelf(entries: entries, folders: try Jellyfin.folders(from: fixture("jellyfin_book_folders")))
    }

    private func book(_ name: String) throws -> AudiobookshelfClient.Book {
        try #require(try shelf().books.first { $0.item.name == name })
    }

    private func detailed(_ name: String) throws -> AudiobookshelfClient.Book {
        Jellyfin.detailed(try book(name), with: try Jellyfin.bookEntries(from: fixture("jellyfin_audiobook_details")).entries)
    }

    @Test func onlyBookLibrariesCount() throws {
        let data = Data(#"{"Items":[{"Id":"m","CollectionType":"music"},{"Id":"b","CollectionType":"books"},{"Id":"x"}]}"#.utf8)
        #expect(try Jellyfin.bookLibraries(from: data) == ["b"])
    }

    // Zwei Dateien mit demselben Album in einem Ordner sind ein Buch, nicht zwei.
    @Test func filesOfOneAlbumMakeOneBook() throws {
        let books = try shelf().books
        #expect(books.map(\.item.name) == ["Benjamin auf hoher See", "Benjamin Blümchen als Apotheker", "Der Fönig", "Neues von Pettersson und Findus"])
        let pettersson = try book("Neues von Pettersson und Findus")
        #expect(pettersson.item.itemId == "fd75e1f8e4f06de5b7784e2125899b10")
        #expect(pettersson.item.uri == "jellyfin://audiobook/fd75e1f8e4f06de5b7784e2125899b10")
        #expect(pettersson.item.mediaType == .audiobook)
        #expect(pettersson.audioFiles.map(\.ino) == ["fd75e1f8e4f06de5b7784e2125899b10", "67a10707107e8dfb84ad5a5dd33ceda5"])
        #expect(pettersson.item.duration == 319.344036 + 445.61415)
    }

    // Eine Serie braucht einen echten Ordner mit mindestens zwei Büchern; die Bibliothekswurzel ist keine.
    @Test func seriesFromFoldersWithSeveralBooks() throws {
        let series = try shelf().series
        #expect(series.map(\.name) == ["Benjamin Blümchen"])
        #expect(series[0].books.map(\.name) == ["Benjamin Blümchen als Apotheker", "Benjamin auf hoher See"])
    }

    @Test func positionsFromTheServer() throws {
        let progress = try shelf().progress
        #expect(progress["jellyfin://audiobook/bfea2f6e02eeedf73e432aacd9170264"]?.finished == true)
        #expect(progress["jellyfin://audiobook/acb8b84f1265624ee7b3a3a6d4ccacf4"] == Jellyfin.BookProgress(seconds: 600, finished: false, lastPlayed: ISODate.parse("2026-12-04T19:00:00.0000000Z")))
        #expect(progress["jellyfin://audiobook/dc3e4a222182e97d3a809c7bf1a22d98"]?.seconds == 0)
        // Erste Datei gehört, in der zweiten 30 Sekunden weit.
        #expect(progress["jellyfin://audiobook/fd75e1f8e4f06de5b7784e2125899b10"]?.seconds == 319.344036 + 30)
        #expect(try book("Benjamin auf hoher See").item.resumePositionMs == 600_000)
    }

    // Im Tag „artist“ stehen Autor und Sprecher zusammen; Autor ist, wer nicht spricht.
    @Test func authorsAreArtistsWhoDoNotNarrate() throws {
        #expect(try book("Benjamin auf hoher See").item.authors == ["Elfie Donnelly"])
        let full = try detailed("Benjamin auf hoher See")
        #expect(full.item.authors == ["Elfie Donnelly"])
        #expect(full.item.narrators == ["Edgar Ott", "Alexander Rosenberg", "Joachim Nottke"])
        #expect(full.item.resumePositionMs == 600_000)
    }

    @Test func chaptersOfOneFile() throws {
        let fönig = try detailed("Der Fönig")
        #expect(fönig.item.details.chapters.map(\.name) == ["Kapitel 1", "Kapitel 2", "Kapitel 3", "Kapitel 4"])
        #expect(fönig.item.details.chapters.map(\.start) == [0, 216.34, 440.699, 746.56])
        #expect(fönig.item.details.chapters.last?.end == 1057.874444)
        #expect(fönig.audioFiles.map(\.ext) == ["m4b"])
        #expect(fönig.item.details.bytes == 25_786_506)
    }

    @Test func eachFileIsAChapterOfABookInSeveralFiles() throws {
        let chapters = try detailed("Neues von Pettersson und Findus").item.details.chapters
        #expect(chapters.map(\.name) == ["Titelmusik Petterson und Findus", "Der Alte beendete"])
        #expect(chapters.map(\.start) == [0, 319.344036])
    }

    @Test func positionFallsIntoItsFile() throws {
        let pettersson = try book("Neues von Pettersson und Findus")
        let spot = try #require(Jellyfin.file(at: 400, in: pettersson))
        #expect(spot.id == "67a10707107e8dfb84ad5a5dd33ceda5")
        #expect(abs(spot.seconds - 80.655964) < 0.000001)
    }

    @Test func positionGoesToItsFile() throws {
        let date = Date(timeIntervalSince1970: 1_764_950_400)
        let requests = client.progressRequests(try book("Neues von Pettersson und Findus"), seconds: 400, finished: false, at: date)
        #expect(requests.count == 1)
        #expect(requests[0].httpMethod == "POST")
        #expect(requests[0].url?.path() == "/UserItems/67a10707107e8dfb84ad5a5dd33ceda5/UserData")
        let body = try JSONSerialization.jsonObject(with: try #require(requests[0].httpBody)) as? [String: Any]
        #expect((body?["PlaybackPositionTicks"] as? NSNumber)?.int64Value == 806_559_640)
        #expect(body?["Played"] as? Bool == false)
        #expect(body?["LastPlayedDate"] as? String == "2025-12-05T16:00:00Z")
    }

    @Test func finishedMarksEveryFile() throws {
        let requests = client.progressRequests(try book("Neues von Pettersson und Findus"), seconds: 0, finished: true, at: .now)
        #expect(requests.compactMap { $0.url?.path() } == ["/UserItems/fd75e1f8e4f06de5b7784e2125899b10/UserData", "/UserItems/67a10707107e8dfb84ad5a5dd33ceda5/UserData"])
        let played = try requests.map { try JSONSerialization.jsonObject(with: try #require($0.httpBody)) as? [String: Any] }
        #expect(played.allSatisfy { $0?["Played"] as? Bool == true })
    }

    // Die Musikfelder dürfen die Felder der Hörbuchliste nicht überschreiben, sonst fehlt der Pfad.
    @Test func bookListKeepsItsFields() throws {
        let request = try #require(client.request("Items", ["IncludeItemTypes": "AudioBook", "Fields": Jellyfin.bookFields]))
        let fields = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "Fields" }?.value
        #expect(fields == "ParentId,Path,SortName,ProductionYear,DateCreated,Genres,Overview")
    }

    @Test func filesStreamUntouched() throws {
        let url = try #require(client.bookFileURL("67a10707107e8dfb84ad5a5dd33ceda5"))
        #expect(url.absoluteString == "https://192.0.2.20/Audio/67a10707107e8dfb84ad5a5dd33ceda5/stream?ApiKey=tok-1&static=true")
    }
}
