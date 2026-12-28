import Testing
@testable import LauschLoungeKit

@Suite("Ende der Reihe")
struct QueueEndTests {
    // Eine zu Ende gehörte Folge blieb im Mini-Player und auf dem Sperrbildschirm stehen.
    @Test func heardItemsLeaveThePlayer() {
        #expect(QueueEnd.clearsPlayer(after: .podcastEpisode) == true)
        #expect(QueueEnd.clearsPlayer(after: .audiobook) == true)
    }

    @Test func musicStays() {
        #expect(QueueEnd.clearsPlayer(after: .track) == false)
        #expect(QueueEnd.clearsPlayer(after: .radio) == false)
    }
}
