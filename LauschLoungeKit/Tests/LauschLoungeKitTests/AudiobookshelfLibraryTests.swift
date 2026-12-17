import Foundation
import Testing
@testable import LauschLoungeKit

// Fixtures abs_*.json: am 04.12.2026 gegen den Audiobookshelf-Server (2.38) mitgeschnitten, gekürzt, Konto-Daten ersetzt.
@Suite("Audiobookshelf-Bibliothek")
struct AudiobookshelfLibraryTests {
    typealias ABS = AudiobookshelfClient
    let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")

    // MARK: Bibliotheken, Bücher, Serien

    @Test func librariesKeepOnlyBooks() throws {
        let libraries = try ABS.libraries(from: fixture("abs_libraries"))
        #expect(libraries == [ABS.Library(id: "4f0124b2-527d-4e2e-8002-b1a1b76c5bae", name: "Bibliothek", mediaType: "book")])

        let mixed = Data(#"{"libraries":[{"id":"p","name":"Podcasts","mediaType":"podcast"},{"id":"b","name":"Bücher","mediaType":"book"}]}"#.utf8)
        #expect(try ABS.libraries(from: mixed).map(\.id) == ["b"])
    }

    @Test func minifiedBookMapsOntoMediaItem() throws {
        let page = try ABS.books(from: fixture("abs_library_items"))
        #expect(page.total == 2704)
        #expect(page.page == 0)
        #expect(page.limit == 3)
        #expect(page.hasMore == true)
        #expect(page.items.map(\.name) == ["1 Uhr 23", "100.000.000 Dollar", "13 Koffer"])

        let book = page.items[0]
        let id = "21033d3d-cd48-4e94-9ecb-8fd9bbe377fb"
        #expect(book.itemId == id)
        #expect(book.provider == "abs")
        #expect(book.uri == "abs://audiobook/\(id)")
        #expect(book.mediaType == .audiobook)
        #expect(book.images == [MediaImage(type: "thumb", path: "/api/items/\(id)/cover", provider: "abs")])
        #expect(book.providerMappings == [ProviderMapping(itemId: id, providerDomain: "abs", providerInstance: "abs")])
        #expect(book.authors.count == 7)
        #expect(book.authors.first == "Lars Eichstaedt")
        #expect(book.authors.last == "Denis Rühle")
        #expect(book.narrators.count == 7)
        #expect(book.narrators.last == "Nico Fröscher")
        #expect(book.subtitle.hasPrefix("Lars Eichstaedt, Diana Gantner"))
        #expect(book.duration == 4813.108345)
        #expect(book.year == 2019)
        #expect(book.publisher == "Lübbe Audio")
        #expect(book.details.genres == ["Fantasy", "Science Fiction"])
        #expect(book.details.description?.hasPrefix("Die angesehene Wissenschaftlerin") == true)
        #expect(book.resumePositionMs == nil)
        #expect(book.fullyPlayed == nil)
    }

    @Test func lastPageHasNoMore() {
        let page = ABS.Page(items: [1, 2], total: 202, page: 2, limit: 100)
        #expect(page.hasMore == false)
        #expect(ABS.Page(items: [1], total: 201, page: 1, limit: 100).hasMore == true)
    }

    @Test func seriesMapOntoAudiobookSeries() throws {
        let page = try ABS.series(from: fixture("abs_series"))
        #expect(page.total == 95)
        #expect(page.items.count == 2)
        let zamonien = page.items[0]
        #expect(zamonien.id == "8999b652-022a-4ad3-ae07-9ad7889d7f75")
        #expect(zamonien.name == "Zamonien")
        #expect(zamonien.books.map(\.name) == ["Die 13 ½ Leben des Käpt'n Blaubär", "Ensel und Krete", "Rumo & Die Wunder im Dunkeln"])
        #expect(zamonien.cover?.itemId == "9dae966e-a611-47ea-afa7-e9cbe19174ff")
        #expect(page.items[1].books.map(\.name) == ["Ende der Stille", "Der Allumfassende", "Yunaska-Island"])
    }

    // Reihenfolge nach Seriennummer, auch wenn der Server anders sortiert; ohne Nummer ans Ende.
    @Test func seriesBooksFollowTheirNumber() throws {
        func book(_ id: String, _ seriesName: String?) -> String {
            let name = seriesName.map { "\"\($0)\"" } ?? "null"
            return #"{"id":"\#(id)","mediaType":"book","media":{"metadata":{"title":"\#(id)","seriesName":\#(name)},"duration":1}}"#
        }
        let json = #"{"results":[{"id":"s1","name":"Reihe","books":["# + [
            book("ohne", nil), book("zehn", "Reihe #10"), book("zwei", "Andere #1, Reihe #2"), book("halb", "Reihe #2.5")
        ].joined(separator: ",") + #"]}],"total":1,"limit":1,"page":0}"#
        let series = try ABS.series(from: Data(json.utf8)).items[0]
        #expect(series.books.map(\.itemId) == ["zwei", "halb", "zehn", "ohne"])
    }

    // MARK: Regale und Fortschritt

    @Test func personalizedShelvesKeepBookRows() throws {
        let progress = try ABS.mediaProgress(from: fixture("abs_me"))
        let shelves = try ABS.shelves(from: fixture("abs_personalized"), progress: progress)
        #expect(shelves.map(\.id) == ["continue-listening", "recently-added"])
        #expect(shelves[0].label == "Continue Listening")
        #expect(shelves[0].books.map(\.itemId) == ["43adfcb7-16c6-4923-bcd7-f7ab9727bfc6", "2da1dc2f-998d-412c-b1ad-8b41b05edd86"])
        #expect(shelves[0].books[0].resumePositionMs == 799_000)
        #expect(shelves[1].books.count == 2)
    }

    @Test func meProgressIsKeyedByItem() throws {
        let progress = try ABS.mediaProgress(from: fixture("abs_me"))
        #expect(progress.count == 3)
        let running = try #require(progress["43adfcb7-16c6-4923-bcd7-f7ab9727bfc6"])
        #expect(running.currentTime == 799)
        #expect(running.duration == 4837)
        #expect(running.isFinished == false)
        #expect(running.resumePositionMs == 799_000)
        #expect(running.lastUpdate == 1_796_378_849_602)
        let done = try #require(progress["273cd5de-a6fc-44c5-b75e-fe28374bac24"])
        #expect(done.isFinished == true)
    }

    @Test func progressKnowsWhenStartedAndFinished() throws {
        let progress = try ABS.mediaProgress(from: fixture("abs_me"))
        let running = try #require(progress["43adfcb7-16c6-4923-bcd7-f7ab9727bfc6"])
        #expect(running.started == Date(timeIntervalSince1970: 1_791_447_675.778))
        #expect(running.finished == nil)
        let done = try #require(progress["273cd5de-a6fc-44c5-b75e-fe28374bac24"])
        #expect(done.started == Date(timeIntervalSince1970: 1_756_581_006.637))
        #expect(done.finished == Date(timeIntervalSince1970: 1_758_027_574))
    }

    @Test func continueListeningCarriesPositions() throws {
        let progress = try ABS.mediaProgress(from: fixture("abs_me"))
        let items = try ABS.inProgress(from: fixture("abs_items_in_progress"), progress: progress)
        #expect(items.map(\.name) == ["Die trügerische Spur", "Der verhexte Eulenstaub"])
        #expect(items[0].resumePositionMs == 799_000)
        #expect(items[0].fullyPlayed == false)
        #expect(items[0].duration == 4837.052449)
        let share = try #require(items[0].progress)
        #expect(abs(share - 799 / 4837.052449) < 1e-9)
        #expect(items[1].resumePositionMs == 1_020_750)
    }

    @Test func hiddenBookLeavesContinueListening() throws {
        // Die Liste des Servers enthält ausgeblendete Bücher weiter, nur der Fortschritt trägt den Merker.
        let me = Data(#"{"mediaProgress":[{"id":"progress-0001","libraryItemId":"43adfcb7-16c6-4923-bcd7-f7ab9727bfc6","currentTime":799,"hideFromContinueListening":true},{"id":"progress-0002","libraryItemId":"2da1dc2f-998d-412c-b1ad-8b41b05edd86","currentTime":1020.75}]}"#.utf8)
        let progress = try ABS.mediaProgress(from: me)
        #expect(progress["43adfcb7-16c6-4923-bcd7-f7ab9727bfc6"]?.hidden == true)
        #expect(progress["43adfcb7-16c6-4923-bcd7-f7ab9727bfc6"]?.id == "progress-0001")
        let items = try ABS.inProgress(from: fixture("abs_items_in_progress"), progress: progress)
        #expect(items.map(\.name) == ["Der verhexte Eulenstaub"])
    }

    @Test func progressKnowsItsOwnId() throws {
        let progress = try ABS.mediaProgress(from: fixture("abs_me"))
        #expect(progress["2da1dc2f-998d-412c-b1ad-8b41b05edd86"]?.id == "progress-0002")
        #expect(progress["2da1dc2f-998d-412c-b1ad-8b41b05edd86"]?.hidden == false)
    }

    @Test func singleProgressDecodes() throws {
        let progress = try JSONDecoder().decode(ABS.Progress.self, from: fixture("abs_progress"))
        #expect(progress.libraryItemId == "43adfcb7-16c6-4923-bcd7-f7ab9727bfc6")
        #expect(progress.currentTime == 799)
        #expect(progress.progress == 0.1651850320446558)
        #expect(progress.isFinished == false)
    }

    @Test func finishedBookIsFullyPlayed() throws {
        let done = ABS.Progress(libraryItemId: "x", currentTime: 4313.478095, duration: 4313.478095, progress: 1, isFinished: true)
        let json = #"{"id":"x","mediaType":"book","media":{"metadata":{"title":"Fertig"},"duration":4313.478095}}"#
        let book = try ABS.book(from: Data(json.utf8), progress: done).item
        #expect(book.fullyPlayed == true)
        #expect(book.resumePositionMs == 4_313_478)
        #expect(book.progress == nil)
    }

    // MARK: Ein Buch vollständig

    @Test func expandedBookHasChaptersAndPeople() throws {
        let book = try ABS.book(from: fixture("abs_item_expanded"))
        let item = book.item
        #expect(book.libraryId == "4f0124b2-527d-4e2e-8002-b1a1b76c5bae")
        #expect(item.itemId == "43adfcb7-16c6-4923-bcd7-f7ab9727bfc6")
        #expect(item.uri == "abs://audiobook/43adfcb7-16c6-4923-bcd7-f7ab9727bfc6")
        #expect(item.name == "Die trügerische Spur")
        #expect(item.authors == ["Arthur Conan Doyle", "R. Austin Freeman"])
        #expect(item.narrators.count == 8)
        #expect(item.narrators.first == "Detlef Bierstedt")
        #expect(item.duration == 4837.052449)
        #expect(item.year == 2026)
        #expect(item.publisher == "Titania Medien")
        #expect(item.details.genres == ["Krimi", "Detektiv"])
        #expect(item.details.description?.hasPrefix("Ein wegen Mordes gesuchter Mann") == true)
        #expect(item.details.chapters == [
            Chapter(position: 0, name: "Kapitel 01", start: 0, end: 91.414),
            Chapter(position: 1, name: "Kapitel 02", start: 91.414, end: 181.001),
            Chapter(position: 2, name: "Kapitel 03", start: 181.001, end: 270.455)
        ])
        #expect(book.audioFiles.map(\.ino) == ["552466"])
        #expect(book.audioFiles[0].ext == "m4b")
    }

    // Mehrteiliges Buch: Startpunkte aus den aufsummierten Dauern, gegengeprüft an den Track-Offsets des Servers.
    @Test func multiFileBookPlaysInARow() throws {
        let book = try ABS.book(from: fixture("abs_item_multi"))
        let tracks = ABS.streamTracks(book.audioFiles)
        #expect(tracks.map(\.ino) == ["5872", "5870", "5855"])
        #expect(tracks.map(\.index) == [1, 2, 3])
        #expect(tracks[0].startOffset == 0)
        #expect(abs(tracks[1].startOffset - 16773.976667) < 1e-6)
        #expect(abs(tracks[2].startOffset - 55089.69) < 1e-6)
        #expect(tracks[2].duration == 20596.053344)
        #expect(tracks[0].mimeType == "audio/mp4")
        #expect(book.item.details.chapters[1] == Chapter(position: 1, name: "Alles Sense 001", start: 16773.976667, end: 16919.478334))
    }

    // Antwort von POST /api/items/batch/get am 04.12.2026 gemessen: {"libraryItems":[<volles Buch>, ...]}.
    @Test func batchReadsEveryBookWithItsFiles() throws {
        let one = String(decoding: try fixture("abs_item_expanded"), as: UTF8.self)
        let two = String(decoding: try fixture("abs_item_multi"), as: UTF8.self)
        let data = Data(#"{"libraryItems":[\#(one),{"id":"kaputt"},\#(two)]}"#.utf8)
        let books = try ABS.books(fromBatch: data)
        #expect(books.map(\.item.itemId) == [try ABS.book(from: fixture("abs_item_expanded")).item.itemId, try ABS.book(from: fixture("abs_item_multi")).item.itemId])
        #expect(books[0].item.details.chapters.count == 3)
        #expect(books[0].audioFiles.map(\.ino) == ["552466"])
        #expect(books[1].audioFiles.map(\.ino) == ["5872", "5870", "5855"])
    }

    @Test func batchRequestAsksForTheIds() throws {
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")
        let request = client.batchRequest(itemIds: ["a", "b"])
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://abs.example/api/items/batch/get")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONDecoder().decode([String: [String]].self, from: try #require(request.httpBody))
        #expect(body == ["libraryItemIds": ["a", "b"]])
    }

    @Test func storedBookReadsBackTheSame() throws {
        let book = try ABS.book(from: fixture("abs_item_multi"))
        let again = try JSONDecoder().decode(ABS.Book.self, from: JSONEncoder().encode(book))
        #expect(again.audioFiles == book.audioFiles)
        #expect(again.libraryId == book.libraryId)
        #expect(again == book)
        #expect(ABS.streamTracks(again.audioFiles) == ABS.streamTracks(book.audioFiles))
    }

    @Test func streamTracksSortByIndex() throws {
        let json = #"{"media":{"audioFiles":[{"ino":"b","index":2,"duration":5,"metadata":{"ext":".mp3","size":1}},{"ino":"a","index":1,"duration":3,"metadata":{"ext":".mp3","size":1}}]}}"#
        let tracks = ABS.streamTracks(try ABS.audioFiles(from: Data(json.utf8)))
        #expect(tracks.map(\.ino) == ["a", "b"])
        #expect(tracks.map(\.startOffset) == [0, 3])
    }

    // MARK: Suche

    @Test func searchFindsBooksSeriesAndPeople() throws {
        let hits = try ABS.search(from: fixture("abs_search"))
        #expect(hits.books.map(\.name) == ["Der Geheimagent", "Der Fönig"])
        #expect(hits.books[0].authors == ["Joseph Conrad"])
        #expect(hits.books[1].authors == ["Dirk Bach", "Walter Moers"])
        #expect(hits.books[1].uri == "abs://audiobook/9c623078-95ae-4079-9dc8-34ec9a1a29ad")
        #expect(hits.series.count == 1)
        #expect(hits.series[0].id == "51f2a2a6-3729-41f1-bbae-c361a98409fe")
        #expect(hits.series[0].name == "Tom Shark - König der Detektive")
        #expect(hits.series[0].books.map(\.name) == ["Dämon Weib", "In Erpresserhänden"])
        #expect(hits.authors == ["Derya Flechtner", "Dietmar Wunder"])
        #expect(hits.narrators == ["Aart Veder"])
        #expect(hits.isEmpty == false)
    }

    @Test func emptySearchIsEmpty() throws {
        let hits = try ABS.search(from: Data(#"{"book":[],"series":[],"authors":[],"narrators":[],"tags":[],"genres":[]}"#.utf8))
        #expect(hits.isEmpty == true)
    }

    // MARK: Anfragen

    @Test func booksCarrySizeAndWhenAdded() throws {
        let book = try #require(try ABS.books(from: fixture("abs_library_items")).items.first)
        #expect(book.details.bytes == 77_021_363)
        #expect(book.details.added == Date(timeIntervalSince1970: 1_698_911_489.660))
    }

    @Test func hiddenSeriesComeFromTheListener() throws {
        #expect(try ABS.hiddenSeries(from: fixture("abs_me")).isEmpty)
        let me = Data(#"{"id":"u1","seriesHideFromContinueListening":["s1","s2"],"mediaProgress":[]}"#.utf8)
        #expect(try ABS.hiddenSeries(from: me) == ["s1", "s2"])
    }

    @Test func continueSeriesRequestsHideAndBringBack() {
        #expect(client.continueSeriesRequest(seriesId: "s1", hidden: true).url?.absoluteString
                == "https://abs.example/api/me/series/s1/remove-from-continue-listening")
        #expect(client.continueSeriesRequest(seriesId: "s1", hidden: false).url?.absoluteString
                == "https://abs.example/api/me/series/s1/readd-to-continue-listening")
        #expect(client.continueSeriesRequest(seriesId: "s1", hidden: true).httpMethod == "GET")
    }

    @Test func hideAndDiscardUseTheProgressId() {
        let hide = client.hideFromContinueListeningRequest(progressId: "progress-0001")
        #expect(hide.url?.absoluteString == "https://abs.example/api/me/progress/progress-0001/remove-from-continue-listening")
        #expect(hide.httpMethod == "GET")
        let discard = client.discardProgressRequest(progressId: "progress-0001")
        #expect(discard.url?.absoluteString == "https://abs.example/api/me/progress/progress-0001")
        #expect(discard.httpMethod == "DELETE")
    }

    @Test func readRequestsHitTheRightRoutes() {
        let lib = "L1"
        #expect(client.librariesRequest().url?.absoluteString == "https://abs.example/api/libraries")
        #expect(client.booksRequest(library: lib, page: 2, limit: 50).url?.absoluteString
                == "https://abs.example/api/libraries/L1/items?desc=1&limit=50&minified=1&page=2&sort=addedAt")
        #expect(client.seriesRequest(library: lib, page: 0, limit: 20).url?.absoluteString
                == "https://abs.example/api/libraries/L1/series?limit=20&page=0")
        #expect(client.personalizedRequest(library: lib).url?.absoluteString == "https://abs.example/api/libraries/L1/personalized")
        #expect(client.inProgressRequest().url?.absoluteString == "https://abs.example/api/me/items-in-progress")
        #expect(client.meRequest().url?.absoluteString == "https://abs.example/api/me")
        #expect(client.bookRequest(itemId: "c7b5").url?.absoluteString == "https://abs.example/api/items/c7b5?expanded=1")
        #expect(client.progressRequest(itemId: "c7b5").url?.absoluteString == "https://abs.example/api/me/progress/c7b5")
        #expect(client.searchRequest(library: lib, query: "Die drei ???").url?.absoluteString
                == "https://abs.example/api/libraries/L1/search?limit=25&q=Die%20drei%20???")
        #expect(client.bookRequest(itemId: "c7b5").value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
        #expect(client.bookRequest(itemId: "c7b5").httpMethod == "GET")
    }

    private struct SentProgress: Decodable, Equatable {
        let currentTime: Double
        let duration: Double
        let progress: Double
        let isFinished: Bool
    }

    @Test func progressUpdateIsAPatchWithAllFields() throws {
        let request = client.progressUpdateRequest(itemId: "43adfcb7", currentTime: 799, duration: 4837)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.absoluteString == "https://abs.example/api/me/progress/43adfcb7")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONDecoder().decode(SentProgress.self, from: #require(request.httpBody))
        #expect(body.currentTime == 799)
        #expect(body.duration == 4837)
        #expect(body.progress == 799.0 / 4837.0)
        #expect(body.isFinished == false)
        let raw = try #require(request.httpBody.flatMap { String(data: $0, encoding: .utf8) })
        #expect(raw.hasPrefix(#"{"currentTime":799,"duration":4837,"isFinished":false,"progress":0.165"#))
    }

    @Test func finishingSendsFullProgress() throws {
        let finished = client.progressUpdateRequest(itemId: "x", currentTime: 100, duration: 4837, isFinished: true)
        let body = try JSONDecoder().decode(SentProgress.self, from: #require(finished.httpBody))
        #expect(body == SentProgress(currentTime: 100, duration: 4837, progress: 1, isFinished: true))

        let past = client.progressUpdateRequest(itemId: "x", currentTime: 5000, duration: 4837)
        #expect(try JSONDecoder().decode(SentProgress.self, from: #require(past.httpBody)).progress == 1)

        let unknown = client.progressUpdateRequest(itemId: "x", currentTime: 12, duration: 0)
        #expect(try JSONDecoder().decode(SentProgress.self, from: #require(unknown.httpBody)).progress == 0)
    }

    // Am 04.12.2026 gemessen: /file/{ino}?token=<key> liefert 206 mit Range, ohne Token 401.
    @Test func streamURLCarriesTheTokenForAVPlayer() {
        #expect(client.streamURL(itemId: "c7b5", ino: "244230").absoluteString == "https://abs.example/api/items/c7b5/file/244230?token=geheim")
        let request = client.streamRequest(itemId: "c7b5", ino: "244230")
        #expect(request.url?.absoluteString == "https://abs.example/api/items/c7b5/file/244230")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer geheim")
    }

    @Test func initKeepsAuthorsAndNarrators() {
        let item = MediaItem(itemId: "1", provider: "abs", name: "B", uri: "abs://audiobook/1", mediaType: .audiobook,
                             authors: ["A"], narrators: ["N"])
        #expect(item.authors == ["A"])
        #expect(item.narrators == ["N"])
        #expect(item.subtitle == "A")
    }
}
