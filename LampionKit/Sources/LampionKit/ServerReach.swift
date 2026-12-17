import Foundation

/// Whether a saved server answers; a server that does not stays saved and says so.
public enum ServerReach: Sendable, Equatable {
    case unknown
    case checking
    case reachable
    /// The secret cannot be read now, such as before the first unlock after a restart.
    case noCredentials
    /// The server answers but no longer takes the sign-in.
    case refused
    case unreachable(String)

    /// Sorts a failed check: a refused sign-in needs a new one, anything else is the way to the server.
    public static func failed(_ error: Error) -> ServerReach {
        // Eine abgebrochene Prüfung sagt nichts über den Server.
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return .unknown }
        return switch error as? MAError {
        case .notConnected: .noCredentials
        case .invalidCredentials, .authenticationFailed: .refused
        default: .unreachable(error.localizedDescription)
        }
    }

    public var isProblem: Bool {
        switch self {
        case .noCredentials, .refused, .unreachable: true
        case .unknown, .checking, .reachable: false
        }
    }
}
