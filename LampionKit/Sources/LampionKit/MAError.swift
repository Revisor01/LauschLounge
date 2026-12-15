import Foundation

/// Errors from talking to a media server or web service.
public enum MAError: Error, Sendable, Equatable, LocalizedError {
    case invalidAddress
    case notConnected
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
        case .authenticationFailed:
            String(localized: "The sign-in has expired. Please sign in again.", bundle: .module)
        case .invalidCredentials:
            String(localized: "User name or password is wrong.", bundle: .module)
        case .server(let code, let details):
            Self.serverText(code: code, details: details)
        case .unexpectedResponse:
            String(localized: "The server sent an unexpected response.", bundle: .module)
        case .timedOut:
            String(localized: "The server did not answer in time.", bundle: .module)
        case .transport(let message):
            message
        }
    }

    /// A readable sentence for an HTTP status, with what the server said appended.
    static func serverText(code: Int, details: String) -> String {
        // Die Wurfstellen geben „HTTP <Status>“ mit; das sagt nichts über den Satz hinaus.
        let said = details == "HTTP \(code)" ? "" : details
        let sentence: String
        switch code {
        case 401, 403:
            sentence = String(localized: "The server refused the sign-in.", bundle: .module)
        case 404:
            sentence = String(localized: "No matching server answers at this address.", bundle: .module)
        case 100...599:
            sentence = String(localized: "The server reports an error (\(code)).", bundle: .module)
        default:
            // Kein HTTP-Status, sondern eine Fehlernummer des Dienstes mit eigener Meldung.
            return said.isEmpty ? String(localized: "The server reports an error (\(code)).", bundle: .module) : said
        }
        return said.isEmpty ? sentence : "\(sentence) \(said)"
    }
}
