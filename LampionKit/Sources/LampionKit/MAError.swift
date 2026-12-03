import Foundation

/// Errors from talking to a Music Assistant server.
public enum MAError: Error, Sendable, Equatable, LocalizedError {
    case invalidAddress
    case notConnected
    case unsupportedServer(schema: Int)
    case setupRequired
    case authenticationFailed
    case invalidCredentials
    case server(code: Int, details: String)
    case unexpectedResponse
    case timedOut
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress:
            String(localized: "The server address is not valid.", bundle: .module)
        case .notConnected:
            String(localized: "Not connected to the server.", bundle: .module)
        case .unsupportedServer(let schema):
            String(localized: "This server is too old (API version \(schema)). Please update Music Assistant to 2.7 or later.", bundle: .module)
        case .setupRequired:
            String(localized: "The server is not set up yet. Open Music Assistant in a browser once and create the first account.", bundle: .module)
        case .authenticationFailed:
            String(localized: "The sign-in has expired. Please sign in again.", bundle: .module)
        case .invalidCredentials:
            String(localized: "User name or password is wrong.", bundle: .module)
        case .server(_, let details):
            details
        case .unexpectedResponse:
            String(localized: "The server sent an unexpected response.", bundle: .module)
        case .timedOut:
            String(localized: "The server did not answer in time.", bundle: .module)
        case .transport(let message):
            message
        }
    }
}
