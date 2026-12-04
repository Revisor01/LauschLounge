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

/// Spotify: the client ID of the person's own Spotify app, then the sign-in at Spotify.
struct SpotifySettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var spotify = model.spotify
        Section {
            if spotify.isSignedIn {
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text("Signed in to Spotify")
                }
                Button("Sign Out of Spotify", role: .destructive) {
                    spotify.signOut()
                    model.music.clear()
                }
            } else {
                TextField("Client ID", text: $spotify.clientId)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Button {
                    spotify.signIn()
                } label: {
                    Label("Sign In with Spotify", systemImage: "person.crop.circle.badge.checkmark")
                }
                .disabled(spotify.clientId.trimmingCharacters(in: .whitespaces).isEmpty)
                if let failed = spotify.signInError {
                    Text(failed).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Spotify")
        } footer: {
            Text("Spotify plays in its own app and Lampion steers it; that needs Premium. Create an app at developer.spotify.com, add \(SpotifyLink.redirectURI) as redirect URI and enter its client ID here.")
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
            Text("Music shows up with Plex or Spotify, audiobooks with Audiobookshelf.")
        }
    }
}
