import Foundation
import Testing
@testable import LauschLoungeKit

struct MAErrorTests {
    @Test func aRefusedStatusSaysTheSignInWasRefused() {
        #expect(MAError.server(code: 401, details: "HTTP 401").localizedDescription == "The server refused the sign-in.")
        #expect(MAError.server(code: 403, details: "HTTP 403").localizedDescription == "The server refused the sign-in.")
    }

    @Test func aMissingPageSaysNoMatchingServerAnswers() {
        #expect(MAError.server(code: 404, details: "HTTP 404").localizedDescription == "No matching server answers at this address.")
    }

    @Test func otherStatusesNameTheNumberInsteadOfTheBareStatus() {
        #expect(MAError.server(code: 502, details: "HTTP 502").localizedDescription == "The server reports an error (502).")
        #expect(MAError.server(code: 500, details: "").localizedDescription == "The server reports an error (500).")
    }

    @Test func whatTheServerSaidFollowsTheSentence() {
        #expect(MAError.server(code: 503, details: "Maintenance").localizedDescription == "The server reports an error (503). Maintenance")
    }

    // Fehlernummern von Diensten wie Subsonic oder Last.fm sind kein HTTP-Status.
    @Test func aServiceErrorKeepsItsOwnMessage() {
        #expect(MAError.server(code: 70, details: "Album not found").localizedDescription == "Album not found")
        #expect(MAError.server(code: 29, details: "").localizedDescription == "The server reports an error (29).")
    }
}
