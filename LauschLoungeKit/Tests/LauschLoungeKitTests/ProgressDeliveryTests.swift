import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Wartende Hörstände zustellen")
struct ProgressDeliveryTests {
    // Ein gelöschtes Buch bliebe sonst für immer in der Warteschlange und ginge bei jeder Meldung wieder hinaus.
    @Test func aBookTheServerNoLongerHasIsRefused() {
        #expect(ProgressDelivery.isRefused(MAError.server(code: 404, details: "HTTP 404")))
        #expect(ProgressDelivery.isRefused(MAError.server(code: 410, details: "HTTP 410")))
    }

    // Kein Netz, ein Server im Neustart oder eine abgelaufene Anmeldung gehen vorbei; der Hörstand wartet.
    @Test func whatMayPassIsNotARefusal() {
        #expect(!ProgressDelivery.isRefused(MAError.server(code: 500, details: "HTTP 500")))
        #expect(!ProgressDelivery.isRefused(MAError.server(code: 502, details: "HTTP 502")))
        #expect(!ProgressDelivery.isRefused(MAError.server(code: 429, details: "HTTP 429")))
        #expect(!ProgressDelivery.isRefused(MAError.server(code: 0, details: "")))
        #expect(!ProgressDelivery.isRefused(MAError.invalidCredentials))
        #expect(!ProgressDelivery.isRefused(MAError.timedOut))
        #expect(!ProgressDelivery.isRefused(URLError(.notConnectedToInternet)))
    }

    private let heard = Date(timeIntervalSince1970: 1_800_000_000)

    // Unterwegs ohne Netz gehört, abends am anderen Gerät weiter: am nächsten Tag darf der alte Stand den neuen nicht ersetzen.
    @Test func aPositionThatWaitedGivesWayToANewerOneOnTheServer() {
        let nextDay = heard.addingTimeInterval(86_400)
        #expect(ProgressDelivery.needsCheck(heardAt: heard, now: nextDay))
        #expect(ProgressDelivery.isOutdated(heardAt: heard, serverUpdated: heard.addingTimeInterval(36_000)))
    }

    @Test func aPositionNewerThanTheServersIsSent() {
        #expect(!ProgressDelivery.isOutdated(heardAt: heard, serverUpdated: heard.addingTimeInterval(-36_000)))
        #expect(!ProgressDelivery.isOutdated(heardAt: heard, serverUpdated: heard))
        // Ein Buch, das der Server noch nie gesehen hat.
        #expect(!ProgressDelivery.isOutdated(heardAt: heard, serverUpdated: nil))
    }

    @Test func aPositionJustHeardGoesOutUnasked() {
        #expect(!ProgressDelivery.needsCheck(heardAt: heard, now: heard))
        #expect(!ProgressDelivery.needsCheck(heardAt: heard, now: heard.addingTimeInterval(ProgressDelivery.fresh)))
        #expect(ProgressDelivery.needsCheck(heardAt: heard, now: heard.addingTimeInterval(ProgressDelivery.fresh + 1)))
    }

    // Stände von vor dieser Änderung tragen keine Zeit; sie gehen wie bisher hinaus, sonst ginge Gehörtes verloren.
    @Test func aPositionWithoutATimeIsSentAsBefore() {
        #expect(!ProgressDelivery.needsCheck(heardAt: nil, now: heard))
        #expect(!ProgressDelivery.isOutdated(heardAt: nil, serverUpdated: heard))
    }
}
