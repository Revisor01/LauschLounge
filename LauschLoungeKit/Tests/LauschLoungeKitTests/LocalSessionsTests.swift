import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Hörsitzungen an Audiobookshelf")
struct LocalSessionsTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let book = SessionKeeper.Book(itemId: "b1", libraryId: "lib", title: "Dark Maine 5", author: "Autorin", duration: 3_600)
    private let other = SessionKeeper.Book(itemId: "b2", libraryId: "lib", title: "Elefantenpups", author: "", duration: 900)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }
    private func ids() -> () -> String {
        var count = 0
        return { count += 1; return "id-\(count)" }
    }

    @Test func listeningOpensASessionFromWhereItBegan() {
        var keeper = SessionKeeper()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        let session = keeper.unsent.first
        #expect(keeper.unsent.count == 1)
        #expect(session?.startedAt == start.addingTimeInterval(-60))
        #expect(session?.startTime == 600)
        #expect(session?.currentTime == 660)
        #expect(session?.timeListening == 60)
    }

    // Ein Neustart der App mitten im Hören (etwa nach einem Update) setzt dieselbe Sitzung fort.
    @Test func aResumeWithinHalfAnHourContinuesTheSession() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        keeper.heard(120, of: book, at: 1_980, now: start.addingTimeInterval(22 * 60), calendar: calendar, makeId: make)
        #expect(keeper.unsent.map(\.id) == ["id-1"])
        #expect(keeper.unsent.first?.timeListening == 180)
        #expect(keeper.unsent.first?.currentTime == 1_980)
        #expect(keeper.unsent.first?.startedAt == start.addingTimeInterval(-60))
    }

    @Test func aLongBreakOrAnotherBookOpensANewSession() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        keeper.heard(60, of: other, at: 60, now: start.addingTimeInterval(120), calendar: calendar, makeId: make)
        keeper.heard(60, of: book, at: 720, now: start.addingTimeInterval(120 + 31 * 60), calendar: calendar, makeId: make)
        #expect(keeper.unsent.map(\.id) == ["id-1", "id-2", "id-3"])
        #expect(keeper.unsent.map(\.libraryItemId) == ["b1", "b2", "b1"])
    }

    // Der Server übernimmt die Stelle der Sitzung und nimmt „gehört“ zurück, sobald mehr als zehn Sekunden fehlen.
    @Test func aBookHeardToTheEndKeepsItsSessionAtTheEnd() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 3_400, now: start, calendar: calendar, makeId: make)
        keeper.heard(60, of: book, at: 3_460, finished: true, now: start.addingTimeInterval(60), calendar: calendar, makeId: make)
        #expect(keeper.unsent.first?.currentTime == 3_600)
        #expect(keeper.unsent.first?.timeListening == 120)
        // Auch eine Sitzung, die erst nach „gehört“ beginnt, steht am Ende; begonnen hat sie, wo wirklich gehört wurde.
        keeper.heard(60, of: other, at: 880, finished: true, now: start.addingTimeInterval(120), calendar: calendar, makeId: make)
        #expect(keeper.unsent.last?.currentTime == 900)
        #expect(keeper.unsent.last?.startTime == 820)
    }

    // Ohne bekannte Länge gibt es kein Ende, auf das die Sitzung zeigen könnte.
    @Test func withoutAKnownLengthTheSessionKeepsThePlace() {
        var keeper = SessionKeeper()
        let unknown = SessionKeeper.Book(itemId: "b3", libraryId: nil, title: "Ohne Länge", author: "", duration: 0)
        keeper.heard(60, of: unknown, at: 500, finished: true, now: start, calendar: calendar, makeId: ids())
        #expect(keeper.unsent.first?.currentTime == 500)
    }

    @Test func nothingHeardOpensNothing() {
        var keeper = SessionKeeper()
        keeper.heard(0, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        keeper.heard(-5, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        #expect(keeper.unsent.isEmpty)
    }

    @Test func aSyncedSessionGoesOnlyWhenItCanNoLongerGrow() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        #expect(keeper.unsent.isEmpty)
        keeper.heard(30, of: book, at: 690, now: start.addingTimeInterval(60), calendar: calendar, makeId: make)
        #expect(keeper.unsent.map(\.id) == ["id-1"])
        #expect(keeper.unsent.first?.timeListening == 90)
        let sent = keeper.unsent
        keeper.heard(30, of: other, at: 30, now: start.addingTimeInterval(120), calendar: calendar, makeId: make)
        keeper.synced(Set(sent.map(\.id)), sent: sent)
        #expect(keeper.unsent.map(\.id) == ["id-2"])
        #expect(keeper.sessions.map(\.id) == ["id-2"])
    }

    // Was sich nach dem Absenden weiter verändert hat, geht noch einmal hinaus.
    @Test func aChangeDuringTheUploadIsSentAgain() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        let sent = keeper.unsent
        keeper.heard(60, of: book, at: 720, now: start.addingTimeInterval(60), calendar: calendar, makeId: make)
        keeper.synced(["id-1"], sent: sent)
        #expect(keeper.unsent.first?.timeListening == 120)
    }

    @Test func aFailedSessionStaysForTheNextTry() {
        var keeper = SessionKeeper()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        keeper.synced([], sent: keeper.unsent)
        #expect(keeper.unsent.count == 1)
    }

    // Was der Server ausdrücklich ablehnt, lehnt er auch beim nächsten Mal ab; es ginge sonst mit jeder Meldung wieder hinaus.
    @Test func aRefusedSessionIsDroppedEvenWhenItIsTheLast() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        keeper.heard(60, of: other, at: 60, now: start.addingTimeInterval(120), calendar: calendar, makeId: make)
        keeper.synced([], refused: ["id-1", "id-2"], sent: keeper.unsent)
        #expect(keeper.sessions.isEmpty)
        #expect(keeper.unsent.isEmpty)
        #expect(!keeper.isOwn("id-1"))
        #expect(keeper.ownDays.isEmpty)
    }

    @Test func aRefusalLeavesTheOtherSessionsAlone() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: make)
        keeper.heard(60, of: other, at: 60, now: start.addingTimeInterval(120), calendar: calendar, makeId: make)
        keeper.synced([], refused: ["id-1"], sent: keeper.unsent)
        #expect(keeper.sessions.map(\.id) == ["id-2"])
        #expect(keeper.unsent.map(\.id) == ["id-2"])
    }

    // Nur ein ausdrückliches Nein zählt; eine Sitzung ohne Auskunft bleibt für den nächsten Versuch.
    @Test func onlyAnExplicitNoCountsAsRefused() throws {
        let data = Data(#"{"results":[{"id":"a","success":true},{"id":"b","success":false,"error":"Media item not found"},{"id":"c"}]}"#.utf8)
        #expect(try AudiobookshelfClient.refusedSessionIds(from: data) == ["b"])
        #expect(try AudiobookshelfClient.syncedSessionIds(from: data) == ["a"])
    }

    @Test func ownSessionsAreKnownAndTheirTimeByServerDay() {
        var keeper = SessionKeeper()
        let make = ids()
        // 23:30 Berliner Zeit, dann über Mitternacht weiter: der Server zählt die Sitzung am Tag ihrer letzten Meldung.
        let late = Date(timeIntervalSince1970: 1_800_052_200)
        keeper.heard(600, of: book, at: 600, now: late, calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        #expect(keeper.ownDays == ["2027-01-15": 600])
        keeper.heard(1_200, of: book, at: 1_800, now: late.addingTimeInterval(1_800), calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        #expect(keeper.ownDays == ["2027-01-16": 1_800])
        #expect(keeper.isOwn("id-1"))
        #expect(!keeper.isOwn("fremd"))
    }

    // Die Statistik des Servers ist bis zu einer Viertelstunde alt, die eigenen Sitzungen wachsen jede Minute.
    @Test func timeElsewhereStaysWhileTheServersFiguresAreOld() {
        var keeper = SessionKeeper()
        let make = ids()
        keeper.heard(600, of: book, at: 600, now: start, calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        let stats = AudiobookshelfClient.ListeningStats(total: 1_600, days: ["2027-01-15": 1_600])
        keeper.statsFetched(holding: keeper.ownDays)
        #expect(stats.without(keeper.countedDays).total == 1_000)
        keeper.heard(60, of: book, at: 660, now: start.addingTimeInterval(60), calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        keeper.heard(300, of: other, at: 300, now: start.addingTimeInterval(360), calendar: calendar, makeId: make)
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        #expect(keeper.ownDays == ["2027-01-15": 960])
        #expect(stats.without(keeper.countedDays).total == 1_000)
        #expect(stats.without(keeper.countedDays).days == ["2027-01-15": 1_000])
        // Mit dem nächsten Abruf stehen die neuen Sitzungen in den Zahlen und gehen wieder ab.
        let fresh = AudiobookshelfClient.ListeningStats(total: 1_960, days: ["2027-01-15": 1_960])
        keeper.statsFetched(holding: keeper.ownDays)
        #expect(fresh.without(keeper.countedDays).total == 1_000)
    }

    // Ein Stand von vor dieser Änderung kennt den Abruf nicht; bis zum nächsten geht wie bisher alles Eigene ab.
    @Test func aKeeperStoredBeforeKnowsNoFetchAndTakesOffAllItsOwn() throws {
        var keeper = SessionKeeper()
        keeper.heard(600, of: book, at: 600, now: start, calendar: calendar, makeId: ids())
        keeper.synced(Set(keeper.unsent.map(\.id)), sent: keeper.unsent)
        var stored = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(keeper)) as? [String: Any])
        stored["counted"] = nil
        let old = try JSONDecoder().decode(SessionKeeper.self, from: JSONSerialization.data(withJSONObject: stored))
        #expect(old.countedDays == ["2027-01-15": 600])
    }

    @Test func theFetchSurvivesBeingStored() throws {
        var keeper = SessionKeeper()
        keeper.statsFetched(holding: ["2027-01-15": 600])
        let back = try JSONDecoder().decode(SessionKeeper.self, from: JSONEncoder().encode(keeper))
        #expect(back.countedDays == ["2027-01-15": 600])
    }

    @Test func keeperSurvivesBeingStored() throws {
        var keeper = SessionKeeper()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        let data = try JSONEncoder().encode(keeper)
        #expect(try JSONDecoder().decode(SessionKeeper.self, from: data) == keeper)
    }

    @Test func uploadCarriesWhatTheServerReads() throws {
        var keeper = SessionKeeper()
        keeper.heard(60, of: book, at: 660, now: start, calendar: calendar, makeId: ids())
        let client = AudiobookshelfClient(base: URL(string: "https://abs.example")!, key: "geheim")
        let device = AudiobookshelfClient.Device(id: "geraet", clientVersion: "1.0", model: "iPhone")
        let request = client.syncLocalSessionsRequest(keeper.unsent, device: device)
        #expect(request.url?.absoluteString == "https://abs.example/api/session/local-all")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let info = try #require(body["deviceInfo"] as? [String: Any])
        #expect(info["deviceId"] as? String == "geraet")
        #expect(info["clientName"] as? String == "Lausch Lounge")
        let session = try #require((body["sessions"] as? [[String: Any]])?.first)
        #expect(session["id"] as? String == "id-1")
        #expect(session["libraryItemId"] as? String == "b1")
        #expect(session["libraryId"] as? String == "lib")
        #expect(session["mediaType"] as? String == "book")
        #expect(session["displayTitle"] as? String == "Dark Maine 5")
        #expect(session["duration"] as? Double == 3_600)
        #expect(session["timeListening"] as? Double == 60)
        #expect(session["startTime"] as? Double == 600)
        #expect(session["currentTime"] as? Double == 660)
        #expect(session["startedAt"] as? Double == 1_799_999_940_000)
        #expect(session["updatedAt"] as? Double == 1_800_000_000_000)
        #expect(session["date"] as? String == "2027-01-15")
        #expect(session["dayOfWeek"] as? String == "Friday")
        #expect(session["playMethod"] as? Int == 3)
    }

    // Antwort wie im Quelltext des Servers (syncLocalSessionsRequest): je Sitzung success, bei Fehlern error.
    @Test func onlySuccessfulSessionsCountAsSynced() throws {
        let data = Data(#"{"results":[{"id":"a","success":true,"progressSynced":true},{"id":"b","success":false,"error":"Media item not found"},{"id":"c","success":true,"progressSynced":false}]}"#.utf8)
        #expect(try AudiobookshelfClient.syncedSessionIds(from: data) == ["a", "c"])
    }

    @Test func ownTimeComesOffTheServersFigures() {
        let stats = AudiobookshelfClient.ListeningStats(total: 5_000, days: ["2027-01-15": 3_000, "2027-01-16": 2_000])
        let rest = stats.without(["2027-01-15": 1_000, "2027-01-16": 2_500, "2027-01-17": 100])
        #expect(rest.days == ["2027-01-15": 2_000])
        #expect(rest.total == 1_400)
        #expect(stats.without([:]) == stats)
    }
}
