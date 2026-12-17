import Foundation
import Observation
import LauschLoungeKit

/// The Plex account and server this iPhone loads music from; signed in once through plex.tv.
@MainActor
@Observable
final class PlexLink {
    enum SignIn: Equatable {
        case idle
        /// Waiting for the person to confirm the code at plex.tv.
        case waiting(URL)
        case failed(String)
    }

    private(set) var signIn: SignIn = .idle
    private(set) var serverName: String?
    /// The plex.tv account signed in, as Plex shows it.
    private(set) var accountName: String?
    private(set) var isSignedIn: Bool
    private(set) var reach = ServerReach.unknown

    @ObservationIgnored private let accountKey = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.plex"))
    @ObservationIgnored private let serverKey = KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.plex.server"))
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    /// The address that answered last; tried first next time.
    @ObservationIgnored private var reachedAddress: URL?

    private static let clientIdKey = "plex.clientId"
    private static let serverIdKey = "plex.serverId"
    private static let serverNameKey = "plex.serverName"
    private static let addressesKey = "plex.addresses"
    private static let accountNameKey = "plex.accountName"

    /// Stays the same for this installation, so plex.tv lists Lausch Lounge as one device.
    let clientId: String

    init() {
        let defaults = ActiveProfile.defaults
        if let known = defaults.string(forKey: Self.clientIdKey) {
            clientId = known
        } else {
            clientId = UUID().uuidString
            defaults.set(clientId, forKey: Self.clientIdKey)
        }
        serverName = defaults.string(forKey: Self.serverNameKey)
        accountName = defaults.string(forKey: Self.accountNameKey)
        // The chosen server counts; whether its token can be read just now is the check's business.
        isSignedIn = defaults.string(forKey: Self.serverIdKey) != nil
            || KeychainItem(service: ActiveProfile.service("de.godsapp.lampion.plex.server")).value?.isEmpty == false
        accountKey.allowWhileLocked()
        serverKey.allowWhileLocked()
    }

    /// Looks for an address of the server that answers, so the settings can say whether it does.
    func check() async {
        guard serverKey.value?.isEmpty == false else {
            reach = .noCredentials
            return
        }
        reach = .checking
        do {
            _ = try await client()
            reach = .reachable
        } catch {
            reach = .failed(error)
        }
    }

    /// Opens the sign-in: a code at plex.tv that the person confirms, then the server is chosen.
    func startSignIn(preferredServer: String? = nil) {
        pollTask?.cancel()
        let account = PlexAccount(clientId: clientId)
        pollTask = Task {
            do {
                let pin = try await account.createPin()
                signIn = .waiting(Plex.signInURL(code: pin.code, clientId: clientId))
                // plex.tv keeps a code for 30 minutes; asking every two seconds feels immediate.
                for _ in 0..<900 {
                    try await Task.sleep(for: .seconds(2))
                    guard let token = try await account.token(for: pin) else { continue }
                    try await finish(token: token, account: account, preferredServer: preferredServer)
                    return
                }
                signIn = .failed(String(localized: "The code expired. Please try again."))
            } catch is CancellationError {
                signIn = .idle
            } catch {
                signIn = .failed(error.localizedDescription)
            }
        }
    }

    func cancelSignIn() {
        pollTask?.cancel()
        pollTask = nil
        signIn = .idle
    }

    func signOut() {
        cancelSignIn()
        accountKey.save("")
        serverKey.save("")
        for key in [Self.serverIdKey, Self.serverNameKey, Self.addressesKey, Self.accountNameKey] { ActiveProfile.defaults.removeObject(forKey: key) }
        serverName = nil
        accountName = nil
        reachedAddress = nil
        isSignedIn = false
        reach = .unknown
    }

    private func finish(token: String, account: PlexAccount, preferredServer: String?) async throws {
        let servers = try await account.servers(token: token)
        guard let server = servers.first(where: { $0.clientIdentifier == preferredServer }) ?? servers.first else {
            signIn = .failed(String(localized: "This Plex account has no server."))
            return
        }
        accountKey.save(token)
        serverKey.save(server.accessToken ?? token)
        let defaults = ActiveProfile.defaults
        defaults.set(server.clientIdentifier, forKey: Self.serverIdKey)
        defaults.set(server.name, forKey: Self.serverNameKey)
        defaults.set(server.addressesToTry.map(\.absoluteString), forKey: Self.addressesKey)
        serverName = server.name
        reachedAddress = nil
        isSignedIn = true
        reach = .reachable
        signIn = .idle
        keepAccountName(try? await account.user(token: token).name)
    }

    /// The owner's plex.tv sign-in, which lists the members of the Plex Home.
    private static var ownerToken: String? {
        KeychainItem(service: ProfileScope.service("de.godsapp.lampion.plex", for: ListenerProfile.mainId)).value.flatMap { $0.isEmpty ? nil : $0 }
    }

    static var ownerIsSignedIn: Bool { ownerToken != nil }

    func ownerHomeUsers() async throws -> [Plex.HomeUser] {
        guard let owner = Self.ownerToken else { throw MAError.notConnected }
        return try await PlexAccount(clientId: clientId).homeUsers(token: owner)
    }

    /// Signs this profile in as a member of the owner's Plex Home, on the owner's server; returns a message when it fails.
    func signIn(asHomeUser user: Plex.HomeUser, pin: String?) async -> String? {
        guard let owner = Self.ownerToken else { return String(localized: "Sign in with Plex in your own profile first.") }
        let account = PlexAccount(clientId: clientId)
        // The owner's profile keeps its settings in the standard defaults.
        let ownerServer = UserDefaults.standard.string(forKey: Self.serverIdKey)
        do {
            let token = try await account.switchUser(uuid: user.uuid, pin: pin, token: owner)
            try await finish(token: token, account: account, preferredServer: ownerServer)
            if case .failed(let reason) = signIn { return reason }
            return nil
        } catch MAError.invalidCredentials {
            return String(localized: "Plex does not accept this PIN.")
        } catch {
            return error.localizedDescription
        }
    }

    /// Sign-ins from before the name was kept learn it once.
    func loadAccountName() async {
        guard isSignedIn, accountName == nil, let token = accountKey.value, !token.isEmpty else { return }
        keepAccountName(try? await PlexAccount(clientId: clientId).user(token: token).name)
    }

    private func keepAccountName(_ name: String?) {
        guard let name else { return }
        accountName = name
        ActiveProfile.defaults.set(name, forKey: Self.accountNameKey)
    }

    /// The music library at the address that answered last; covers need an address right away.
    var musicClientNow: PlexMusicClient? {
        guard let token = serverKey.value, !token.isEmpty else { return nil }
        let stored = (ActiveProfile.defaults.stringArray(forKey: Self.addressesKey) ?? []).compactMap(URL.init(string:))
        // Cover addresses carry the token, so an unchecked plain http address in a foreign network would get it.
        guard let address = reachedAddress ?? stored.first(where: Plex.sendsTokenUnchecked) else { return nil }
        return PlexMusicClient(base: address, token: token, clientId: clientId)
    }

    func musicClient() async throws -> PlexMusicClient {
        let server = try await client()
        guard let token = serverKey.value else { throw MAError.authenticationFailed }
        return PlexMusicClient(base: server.base, token: token, clientId: clientId)
    }

    /// The server at the first address that answers: at home the local one, on the go the remote or relay.
    func client() async throws -> PlexServerClient {
        guard let token = serverKey.value, !token.isEmpty else { throw MAError.authenticationFailed }
        let stored = (ActiveProfile.defaults.stringArray(forKey: Self.addressesKey) ?? []).compactMap(URL.init(string:))
        let addresses = (reachedAddress.map { [$0] } ?? []) + stored.filter { $0 != reachedAddress }
        let serverId = ActiveProfile.defaults.string(forKey: Self.serverIdKey)
        for address in addresses {
            let candidate = PlexServerClient(base: address, token: token, clientId: clientId)
            if await candidate.reachable(machineIdentifier: serverId) {
                reachedAddress = address
                return candidate
            }
        }
        throw MAError.server(code: 0, details: String(localized: "The Plex server does not answer."))
    }
}

/// Tracks loaded together, as one album or playlist.
struct DownloadedCollection: Identifiable {
    let id: String
    /// The album or playlist they were loaded with; nil for single tracks.
    let collection: MediaItem?
    let records: [DownloadRecord]

    var title: String { collection?.name ?? records.first?.item.album?.name ?? records.first?.item.name ?? "" }
    var subtitle: String { collection?.subtitle.nilIfEmpty ?? records.first?.item.subtitle ?? "" }
    var artwork: MediaImage? { collection?.thumb ?? records.first?.item.thumb }
    var bytes: Int64 { records.reduce(0) { $0 + $1.bytes } }

    static func ordered(_ records: [DownloadRecord]) -> [DownloadRecord] { DownloadRecord.albumOrder(records) }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
