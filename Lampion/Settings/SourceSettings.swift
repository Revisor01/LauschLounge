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
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text(verbatim: link.server?.host() ?? "Audiobookshelf")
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
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text(verbatim: [link.user, link.server?.host()].compactMap { $0 }.joined(separator: " @ "))
                }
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
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text(verbatim: [link.user, link.server?.host()].compactMap { $0 }.joined(separator: " @ "))
                }
                Button("Disconnect", role: .destructive) {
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
            Text("Music from your Jellyfin server. Lampion signs in once and keeps only the token in this iPhone's keychain, not the password.")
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
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text("Connected to \(plex.serverName ?? "Plex")")
                }
                PlexLibraryToggles()
                Button("Sign Out of Plex", role: .destructive) {
                    plex.signOut()
                    model.plexMusic.clear()
                    model.music.clear()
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
            }
        } header: {
            Text("Plex")
        } footer: {
            Text("Your music libraries from your Plex server, at home and on the go; each library switched on here can be picked in the music tab. You sign in at plex.tv; the token stays in this iPhone's keychain.")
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

/// Which of the server's music libraries the music tab shows; each one becomes a source of its own.
struct PlexLibraryToggles: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.plexMusic
        Group {
            ForEach(store.libraries) { library in
                Toggle(isOn: Binding(
                    get: { store.isEnabled(library) },
                    set: { store.setEnabled(library, $0) }
                )) {
                    Label { Text(verbatim: library.title) } icon: { Image(systemName: "music.note.house") }
                }
            }
            if let failed = store.librariesError {
                Text(failed).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { await store.loadLibraries() }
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
            Text("Music shows up with Plex, Jellyfin or a Subsonic server, audiobooks with Audiobookshelf.")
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
