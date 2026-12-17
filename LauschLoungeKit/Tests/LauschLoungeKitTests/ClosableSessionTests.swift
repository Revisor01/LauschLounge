import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Geschlossene Download-Sitzung")
@MainActor
struct ClosableSessionTests {
    private let request = URLRequest(url: URL(string: "https://example.invalid/folge.mp3")!)

    @Test func openSessionHandsOutTasks() throws {
        let session = ClosableSession(URLSession(configuration: .ephemeral))
        let task = try #require(session.downloadTask(with: request))
        #expect(task.originalRequest?.url == request.url)
        #expect(task.state == .suspended)
        session.close()
    }

    // Nach dem Profilwechsel lief ein Feed-Abruf des alten Profils weiter und warf beim nächsten Download.
    @Test func closedSessionRefusesInsteadOfThrowing() {
        let session = ClosableSession(URLSession(configuration: .ephemeral))
        session.close()
        #expect(session.isClosed)
        #expect(session.downloadTask(with: request) == nil)
    }
}
