import Foundation
import Testing
@testable import LampionKit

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
}
