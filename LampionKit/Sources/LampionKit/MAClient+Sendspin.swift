import Foundation

extension MAClient {
    /// Pairs this app's own player with the server, which reads the client key and pairing key from the token.
    public func pairAppPlayer(token: SendspinPairingToken) async throws {
        _ = try await sender.send("sendspin/pair_web_player", ["pairing_token": .string(token.text)])
    }
}
