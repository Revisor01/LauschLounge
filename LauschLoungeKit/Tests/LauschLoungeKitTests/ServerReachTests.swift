import Foundation
import Testing
@testable import LauschLoungeKit

struct ServerReachTests {
    // Ein Server, der nicht antwortet, gilt als nicht erreichbar, nicht als abgemeldet.
    @Test func aServerThatDoesNotAnswerIsUnreachable() {
        let error = URLError(.cannotConnectToHost)
        #expect(ServerReach.failed(error) == .unreachable(error.localizedDescription))
        #expect(ServerReach.failed(MAError.timedOut) == .unreachable(MAError.timedOut.localizedDescription))
        #expect(ServerReach.failed(error).isProblem)
    }

    @Test func aRefusedSignInAndAMissingSecretAreToldApart() {
        #expect(ServerReach.failed(MAError.invalidCredentials) == .refused)
        #expect(ServerReach.failed(MAError.authenticationFailed) == .refused)
        #expect(ServerReach.failed(MAError.notConnected) == .noCredentials)
    }

    @Test func onlyFailuresAreProblems() {
        #expect(!ServerReach.reachable.isProblem)
        #expect(!ServerReach.checking.isProblem)
        #expect(!ServerReach.unknown.isProblem)
        #expect(ServerReach.refused.isProblem)
    }

    @Test func aCancelledCheckSaysNothingAboutTheServer() {
        #expect(ServerReach.failed(URLError(.cancelled)) == .unknown)
        #expect(ServerReach.failed(CancellationError()) == .unknown)
        #expect(ServerReach.failed(URLError(.timedOut)).isProblem)
    }
}
