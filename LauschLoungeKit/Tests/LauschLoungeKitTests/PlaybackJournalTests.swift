import Foundation
import Testing
@testable import LauschLoungeKit

struct PlaybackJournalTests {
    @Test func keepsOnlyTheNewestEntries() {
        var journal = PlaybackJournal()
        for number in 0..<(PlaybackJournal.limit + 5) { journal.note(.paused, "\(number)") }
        #expect(journal.entries.count == PlaybackJournal.limit)
        #expect(journal.entries.first?.detail == "5")
        #expect(journal.entries.last?.detail == "\(PlaybackJournal.limit + 4)")
    }

    @Test func textListsNewestFirst() {
        var journal = PlaybackJournal()
        journal.note(.started, "Book", at: Date(timeIntervalSince1970: 0))
        journal.note(.interrupted, "began", at: Date(timeIntervalSince1970: 61))
        #expect(journal.text(timeZone: TimeZone(identifier: "UTC")!) == "1970-01-01T00:01:01 interrupted: began\n1970-01-01T00:00:00 started: Book")
    }

    @Test func surviveARoundTrip() throws {
        var journal = PlaybackJournal()
        journal.note(.route, "oldDeviceUnavailable → Speaker", at: Date(timeIntervalSince1970: 100))
        let decoded = try JSONDecoder().decode(PlaybackJournal.self, from: JSONEncoder().encode(journal))
        #expect(decoded == journal)
    }

    @Test func clearEmpties() {
        var journal = PlaybackJournal()
        journal.note(.failed, "x")
        journal.clear()
        #expect(journal.entries.isEmpty)
    }
}
