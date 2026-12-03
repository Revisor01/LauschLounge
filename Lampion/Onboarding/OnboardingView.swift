import SwiftUI
import Network
import LampionKit

/// First run: find the server, then sign in.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var browser = ServerBrowser()
    @State private var addressText = ""
    @State private var checking = false
    @State private var server: (address: ServerAddress, info: ServerInfo)?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "light.cylindrical.ceiling")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(Theme.accent)
                        Text("Lampion")
                            .font(.largeTitle.bold())
                        Text("Your music, audiobooks, podcasts and radio from Music Assistant, on every speaker in the house.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                if !browser.servers.isEmpty {
                    Section("Found on this network") {
                        ForEach(browser.servers) { found in
                            Button {
                                addressText = found.address.baseURL.absoluteString
                                Task { await check() }
                            } label: {
                                LabeledContent(found.name, value: found.address.baseURL.host() ?? "")
                            }
                        }
                    }
                }

                Section {
                    TextField("music.local:8095", text: $addressText)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.continue)
                        .onSubmit { Task { await check() } }
                    Button {
                        Task { await check() }
                    } label: {
                        HStack {
                            Text("Continue")
                            if checking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(addressText.isEmpty || checking)
                } header: {
                    Text("Server address")
                } footer: {
                    Text("The address you use to open Music Assistant in a browser. Away from home, use a VPN such as Tailscale or the server's own remote access.")
                }

                if let message {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationDestination(isPresented: Binding(get: { server != nil }, set: { if !$0 { server = nil } })) {
                if let server {
                    SignInView(address: server.address, info: server.info)
                }
            }
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }

    private func check() async {
        message = nil
        guard let address = ServerAddress(userInput: addressText) else {
            message = MAError.invalidAddress.localizedDescription
            return
        }
        checking = true
        defer { checking = false }
        do {
            let info = try await MAHTTPClient(address: address).serverInfo()
            if !info.isSupported {
                message = MAError.unsupportedServer(schema: info.schemaVersion).localizedDescription
            } else if info.onboardDone == false {
                message = MAError.setupRequired.localizedDescription
            } else {
                server = (address, info)
            }
        } catch {
            message = String(localized: "No Music Assistant server answers at this address.")
        }
    }
}

/// Sign-in with a Music Assistant user.
struct SignInView: View {
    @Environment(AppModel.self) private var model
    let address: ServerAddress
    let info: ServerInfo

    @State private var username = ""
    @State private var password = ""
    @State private var working = false
    @State private var message: String?
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    var body: some View {
        Form {
            Section {
                LabeledContent("Server", value: info.name ?? address.baseURL.host() ?? "")
                LabeledContent("Version", value: info.serverVersion)
            }
            Section {
                TextField("User name", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await signIn() } }
            } footer: {
                Text("The account you use in Music Assistant. Lampion keeps only a sign-in token, never the password.")
            }
            Section {
                Button {
                    Task { await signIn() }
                } label: {
                    HStack {
                        Text("Sign In")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(username.isEmpty || password.isEmpty || working)
            }
            if let message {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle("Sign In")
        .onAppear { focus = .username }
    }

    private func signIn() async {
        message = nil
        working = true
        defer { working = false }
        do {
            let http = MAHTTPClient(address: address)
            let sessionToken = try await http.login(username: username, password: password)
            let token = await longLivedToken(using: sessionToken) ?? sessionToken
            try model.signIn(account: Account(address: address, username: username, serverName: info.name), token: token)
        } catch {
            message = error.localizedDescription
        }
    }

    /// A one-year token, so the session does not expire after 30 idle days.
    private func longLivedToken(using sessionToken: String) async -> String? {
        let client = MAHTTPClient(address: address, token: sessionToken)
        let name = "Lampion · \(UIDevice.current.name)"
        let result = try? await client.send("auth/token/create", ["name": .string(name)])
        return result?.stringValue
    }
}

/// Finds Music Assistant servers announced on the local network.
@MainActor
@Observable
final class ServerBrowser {
    struct Found: Identifiable, Hashable {
        let name: String
        let address: ServerAddress
        var id: String { address.baseURL.absoluteString }
    }

    private(set) var servers: [Found] = []
    private var browser: NWBrowser?

    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_mass._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap(Self.found(from:))
            Task { @MainActor in self?.servers = Array(Set(found)).sorted { $0.name < $1.name } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    nonisolated private static func found(from result: NWBrowser.Result) -> Found? {
        guard case .bonjour(let record) = result.metadata,
              let base = record["base_url"], let address = ServerAddress(userInput: base) else { return nil }
        var name = address.baseURL.host() ?? base
        if case .service(let serviceName, _, _, _) = result.endpoint { name = serviceName }
        return Found(name: name, address: address)
    }
}
