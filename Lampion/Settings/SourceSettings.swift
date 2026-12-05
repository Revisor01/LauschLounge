import SwiftUI
import LampionKit

/// Audiobookshelf: address and API key, checked before they are kept.
struct AudiobookshelfSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var key = ""
    @State private var message: String?
    @State private var checking = false

    var body: some View {
        let link = model.audiobookshelf
        Section {
            if link.isConnected {
                AccountRow(name: link.userName, server: link.server?.host() ?? "Audiobookshelf")
                    .task { await link.loadUserName() }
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
                TextField("https://audiobookshelf.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("API key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(server.isEmpty || key.isEmpty || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Audiobookshelf")
        } footer: {
            Text("Audiobooks with their progress, synced with Audiobookshelf. Create an API key in Audiobookshelf under Settings › API Keys. It stays in this iPhone's keychain.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = await model.audiobookshelf.save(server: server, key: key)
        if message == nil {
            key = ""
            Task { await model.books.load(force: true) }
        }
    }
}

/// A Subsonic server such as Navidrome: address, name and password, checked before they are kept.
struct SubsonicSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var message: String?
    @State private var checking = false

    var body: some View {
        let link = model.subsonic
        Section {
            if link.isConnected {
                AccountRow(name: link.user, server: link.server?.host() ?? "")
                Button("Disconnect", role: .destructive) {
                    link.remove()
                    model.music.clear()
                }
            } else {
                TextField("https://music.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("User Name", text: $user)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(server.isEmpty || user.isEmpty || password.isEmpty || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Navidrome and Subsonic")
        } footer: {
            Text("Music from Navidrome or another server that speaks Subsonic, such as Gonic or Airsonic. The password stays in this iPhone's keychain and never travels to the server itself.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = await model.subsonic.save(server: server, user: user, password: password)
        if message == nil {
            password = ""
            model.music.clear()
        }
    }
}

/// Jellyfin: address, name and password; only the token from signing in is kept.
struct JellyfinSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var message: String?
    @State private var checking = false

    var body: some View {
        let link = model.jellyfin
        Section {
            if link.isConnected {
                AccountRow(name: link.user, server: link.server?.host() ?? "")
                Toggle("Audiobooks", isOn: Binding(get: { model.books.usesJellyfin }, set: { model.books.setUsesJellyfin($0) }))
                Button("Disconnect", role: .destructive) {
                    model.books.setUsesJellyfin(false)
                    link.remove()
                    model.music.clear()
                }
            } else {
                TextField("https://jellyfin.example", text: $server)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("User Name", text: $user)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(server.isEmpty || user.isEmpty || password.isEmpty || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Jellyfin")
        } footer: {
            Text("Music and audiobooks from your Jellyfin server. Lausch Lounge signs in once and keeps only the token in this iPhone's keychain, not the password. With Audiobookshelf connected as well, Jellyfin's audiobooks start switched off, so books do not show twice.")
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        message = await model.jellyfin.save(server: server, user: user, password: password)
        if message == nil {
            password = ""
            model.music.clear()
        }
    }
}

/// Plex: signed in once at plex.tv, Lampion never sees the password.
struct PlexSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let plex = model.plex
        Section {
            if plex.isSignedIn {
                AccountRow(name: plex.accountName, server: plex.serverName ?? "Plex")
                    .task { await plex.loadAccountName() }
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
            Text("Your music libraries from your Plex server, at home and on the go; each library set to music here can be picked in the music tab. A library set to audiobooks shows on the audiobook shelf instead, each album as one book. You sign in at plex.tv; the token stays in this iPhone's keychain.")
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

/// Which account a source uses, and on which server.
struct AccountRow: View {
    let name: String?
    let server: String

    var body: some View {
        LabeledContent {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
        } label: {
            if let name {
                Text("Signed in as \(name)")
                Text(verbatim: server)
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
