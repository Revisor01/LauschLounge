import SwiftUI
import LauschLoungeKit

/// Audiobookshelf: address with name and password or with an API key, checked before they are kept.
struct AudiobookshelfSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var method = SignInMethod.password
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var key = ""
    @State private var message: String?
    @State private var checking = false

    private var complete: Bool {
        !server.isEmpty && (method == .apiKey ? !key.isEmpty : !user.isEmpty && !password.isEmpty)
    }

    var body: some View {
        let link = model.audiobookshelf
        Section {
            if link.isConnected {
                AccountRow(name: link.userName, server: link.server?.host() ?? "Audiobookshelf", viaKey: link.usesKey)
                    .task { await link.loadUserName() }
                ServerReachRow(reach: link.reach) {
                    await link.check()
                    if link.reach == .reachable { await model.books.load(force: true) }
                }
                if !model.books.hiddenSeries.isEmpty {
                    NavigationLink {
                        HiddenSeriesView()
                    } label: {
                        LabeledContent("Hidden Series") { Text(verbatim: "\(model.books.hiddenSeries.count)") }
                    }
                }
                Button("Disconnect", role: .destructive) {
                    link.remove()
                    model.books.clear()
                }
            } else {
                SignInMethodPicker(method: $method)
                TextField("https://audiobookshelf.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if method == .apiKey {
                    SecureField("API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    TextField("User Name", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(!complete || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Audiobookshelf")
        } footer: {
            Text("Audiobooks with their progress, synced with Audiobookshelf. Sign in with name and password, or with an API key you create in Audiobookshelf under Settings › API Keys. Listen Lounge does not keep the password, only a token that renews itself; token or key stay in this device's keychain.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = method == .apiKey
            ? await model.audiobookshelf.save(server: server, key: key)
            : await model.audiobookshelf.save(server: server, user: user, password: password)
        if message == nil {
            password = ""
            key = ""
            Task { await model.books.load(force: true) }
        }
    }
}

/// A Subsonic server such as Navidrome: address with name and password or with a key, checked before they are kept.
struct SubsonicSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var method = SignInMethod.password
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var key = ""
    @State private var message: String?
    @State private var checking = false

    private var complete: Bool {
        !server.isEmpty && (method == .apiKey ? !key.isEmpty : !user.isEmpty && !password.isEmpty)
    }

    var body: some View {
        let link = model.subsonic
        Section {
            if link.isConnected {
                AccountRow(name: link.user, server: link.server?.host() ?? "", viaKey: link.usesKey)
                ServerReachRow(reach: link.reach) {
                    await link.check()
                    if link.reach == .reachable { await model.music.loadHome(force: true) }
                }
                Button("Disconnect", role: .destructive) {
                    link.remove()
                    model.music.clear()
                }
            } else {
                SignInMethodPicker(method: $method)
                TextField("https://music.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if method == .apiKey {
                    SecureField("API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    TextField("User Name", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(!complete || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Navidrome and Subsonic")
        } footer: {
            Text("Music from Navidrome or another server that speaks Subsonic, such as Gonic or Airsonic. Sign in with name and password, or with a key that Navidrome 0.65 and later makes for each player and can revoke at any time. Password and key stay in this device's keychain; the password itself never travels to the server.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = method == .apiKey
            ? await model.subsonic.save(server: server, apiKey: key)
            : await model.subsonic.save(server: server, user: user, password: password)
        if message == nil {
            password = ""
            key = ""
            model.music.clear()
        }
    }
}

/// Jellyfin: address and name with a password or a dashboard key; only the token or key is kept.
struct JellyfinSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var method = SignInMethod.password
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var key = ""
    @State private var message: String?
    @State private var checking = false

    private var complete: Bool {
        !server.isEmpty && !user.isEmpty && (method == .apiKey ? !key.isEmpty : !password.isEmpty)
    }

    var body: some View {
        let link = model.jellyfin
        Section {
            if link.isConnected {
                AccountRow(name: link.user, server: link.server?.host() ?? "", viaKey: link.usesKey)
                ServerReachRow(reach: link.reach) {
                    await link.check()
                    if link.reach == .reachable { await model.music.loadHome(force: true) }
                }
                Toggle("Audiobooks", isOn: Binding(get: { model.books.usesJellyfin }, set: { model.books.setUsesJellyfin($0) }))
                Button("Disconnect", role: .destructive) {
                    model.books.setUsesJellyfin(false)
                    link.remove()
                    model.music.clear()
                }
            } else {
                SignInMethodPicker(method: $method)
                TextField("https://jellyfin.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("User Name", text: $user)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if method == .apiKey {
                    SecureField("API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } else {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                }
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(!complete || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Jellyfin")
        } footer: {
            Text("Music and audiobooks from your Jellyfin server. Sign in with name and password, or with a key from the Jellyfin dashboard under API Keys and the name of the user whose library shows. A key opens the whole server, so children's profiles are better signed in with their own name and password. Listen Lounge keeps only the token or key in this device's keychain, not the password. With Audiobookshelf connected as well, Jellyfin's audiobooks start switched off, so books do not show twice.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = method == .apiKey
            ? await model.jellyfin.save(server: server, apiKey: key, user: user)
            : await model.jellyfin.save(server: server, user: user, password: password)
        if message == nil {
            password = ""
            key = ""
            model.music.clear()
        }
    }
}

/// Name and password, or a key made on the server.
enum SignInMethod: Hashable {
    case password, apiKey
}

struct SignInMethodPicker: View {
    @Binding var method: SignInMethod

    var body: some View {
        Picker("Sign In With", selection: $method) {
            Text("Password").tag(SignInMethod.password)
            Text("API key").tag(SignInMethod.apiKey)
        }
        .pickerStyle(.segmented)
    }
}

/// Plex: signed in once at plex.tv, Lausch Lounge never sees the password.
struct PlexSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let plex = model.plex
        Section {
            if plex.isSignedIn {
                AccountRow(name: plex.accountName, server: plex.serverName ?? "Plex")
                    .task { await plex.loadAccountName() }
                ServerReachRow(reach: plex.reach) {
                    await plex.check()
                    if plex.reach == .reachable {
                        await model.plexMusic.loadLibraries()
                        await model.music.loadHome(force: true)
                    }
                }
                PlexLibraryToggles()
                Button("Sign Out of Plex", role: .destructive) {
                    plex.signOut()
                    model.plexMusic.clear()
                    model.music.clear()
                    model.books.serverSwitched("plex")
                }
            } else {
                Button {
                    plex.startSignIn()
                } label: {
                    HStack {
                        Label("Sign In with Plex", systemImage: "person.crop.circle.badge.checkmark")
                        if case .waiting = plex.signIn { Spacer(); ProgressView() }
                    }
                }
                if case .failed(let reason) = plex.signIn {
                    Text(reason).font(.footnote).foregroundStyle(.red)
                }
                if model.profile.isChild, PlexLink.ownerIsSignedIn {
                    NavigationLink {
                        PlexHomeUserPicker()
                    } label: {
                        Label("Choose a Plex Home User", systemImage: "person.2")
                    }
                }
            }
        } header: {
            Text("Plex")
        } footer: {
            Text("Your music libraries from your Plex server, at home and on the go; each library set to music here can be picked in the music tab. A library set to audiobooks shows on the audiobook shelf instead, each album as one book. You sign in at plex.tv; the token stays in this device's keychain.")
        }
        .sheet(isPresented: Binding(
            get: { if case .waiting = plex.signIn { true } else { false } },
            set: { if !$0, case .waiting = plex.signIn { plex.cancelSignIn() } }
        )) {
            if case .waiting(let url) = plex.signIn {
                SafariView(url: url).ignoresSafeArea()
            }
        }
    }
}

/// What each of the server's music libraries is for: the music tab, the audiobook shelf or nothing.
struct PlexLibraryToggles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.plexMusic
        Group {
            ForEach(store.libraries) { library in
                Picker(selection: Binding(
                    get: { store.use(of: library) },
                    set: { use in
                        let books = store.bookLibraries
                        store.setUse(use, for: library)
                        if books != store.bookLibraries { model.books.serverSwitched("plex") }
                    }
                )) {
                    Text("Music").tag(LibraryUse.music)
                    Text("Audiobooks").tag(LibraryUse.audiobooks)
                    Text("Off").tag(LibraryUse.off)
                } label: {
                    Label { Text(verbatim: library.title) } icon: { Image(systemName: Self.symbol(store.use(of: library))) }
                }
            }
            if let failed = store.librariesError {
                Text(failed).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { await store.loadLibraries() }
    }

    private static func symbol(_ use: LibraryUse) -> String {
        switch use {
        case .music: "music.note.house"
        case .audiobooks: "books.vertical"
        case .off: "eye.slash"
        }
    }
}

/// Podcasts and radio need no account; whoever does not use them hides their tab.
struct TabSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("Podcasts", isOn: $model.showsPodcasts)
            Toggle("Radio", isOn: $model.showsRadio)
        } header: {
            Text("Tabs")
        } footer: {
            Text("Music shows up with Plex, Jellyfin or a Subsonic server, audiobooks with Audiobookshelf or Jellyfin.")
        }
    }
}

/// Whether podcasts, their progress and favorite stations go to the listener's other devices.
struct CloudSyncSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var cloud = model.cloud
        Section {
            Toggle("Sync with iCloud", isOn: $cloud.isEnabled)
        } footer: {
            Text("Followed podcasts, how far each episode was heard and favorite stations stay the same on your iPhone and iPad. Server accounts stay on each device.")
        }
    }
}

/// Whether a saved server answers; checked when the settings open, again on request.
struct ServerReachRow: View {
    let reach: ServerReach
    let check: () async -> Void
    @State private var started = false

    var body: some View {
        Group {
            switch reach {
            case .unknown, .checking:
                LabeledContent("Checking the connection…") { ProgressView() }
            case .reachable:
                Label("Reachable", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            case .noCredentials:
                problem("The sign-in cannot be read right now. Unlock the device and try again.")
            case .refused:
                problem("The server no longer accepts the sign-in. Disconnect and sign in again.")
            case .unreachable(let reason):
                problem("Not reachable: \(reason)")
            }
        }
        .task {
            guard !started else { return }
            started = true
            // Eigener Task, weil das Umbauen der Liste nach dem Anmelden die Prüfung sonst abbricht.
            await Task { await check() }.value
        }
    }

    private func problem(_ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(text)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.subheadline)
            Button("Try Again", systemImage: "arrow.clockwise") {
                Task { await check() }
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Which account a source uses, and on which server.
struct AccountRow: View {
    let name: String?
    let server: String
    var viaKey = false

    var body: some View {
        LabeledContent {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
        } label: {
            if let name {
                Text("Signed in as \(name)")
            } else if viaKey {
                Text("Signed in with an API key")
            }
            if viaKey, name != nil {
                Text("\(server) · API key")
            } else {
                Text(verbatim: server)
            }
        }
    }
}

/// The members of the owner's Plex Home; a managed account for children has no sign-in of its own.
struct PlexHomeUserPicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var users: [Plex.HomeUser] = []
    @State private var message: String?
    @State private var asking: Plex.HomeUser?
    @State private var pin = ""
    @State private var working = false

    var body: some View {
        List {
            Section {
                ForEach(users) { user in
                    Button {
                        if user.protected {
                            pin = ""
                            asking = user
                        } else {
                            Task { await choose(user, pin: nil) }
                        }
                    } label: {
                        LabeledContent {
                            if user.restricted { Text("Restricted") }
                        } label: {
                            Label { Text(verbatim: user.name) } icon: { Image(systemName: user.protected ? "lock" : "person") }
                        }
                    }
                    .disabled(working)
                }
            } footer: {
                Text("Restricted members are the managed accounts of your Plex Home. In Plex, choose which libraries each one sees.")
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
        .overlay { if users.isEmpty, message == nil { ProgressView() } }
        .navigationTitle("Plex Home")
        .task {
            do {
                users = try await model.plex.ownerHomeUsers()
            } catch {
                message = error.localizedDescription
            }
        }
        .alert("PIN", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { user in
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
            Button("Sign In") { Task { await choose(user, pin: pin) } }
            Button("Cancel", role: .cancel) {}
        } message: { user in
            Text("The PIN of \(user.name) in Plex.")
        }
    }

    private func choose(_ user: Plex.HomeUser, pin: String?) async {
        working = true
        defer { working = false }
        message = await model.plex.signIn(asHomeUser: user, pin: pin)
        if message == nil { dismiss() }
    }
}
