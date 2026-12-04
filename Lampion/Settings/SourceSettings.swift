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

/// Spotify: preferably one's own bridge, address and key; the Web API with an own client ID stays as the other way.
struct SpotifySettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var key = ""
    @State private var checking = false

    var body: some View {
        @Bindable var spotify = model.spotify
        Section {
            if let bridge = spotify.bridge {
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text(verbatim: bridge.base.host() ?? "Spotify")
                }
                if let pairing = spotify.pairing {
                    PairingRow(pairing: pairing)
                    Button("Check Again") { Task { await spotify.checkPairing() } }
                }
                Button("Disconnect", role: .destructive) {
                    spotify.removeBridge()
                    model.music.clear()
                }
            } else {
                TextField("https://spotify.example", text: $address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Key", text: $key)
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
                .disabled(address.isEmpty || key.isEmpty || checking)
                if let failed = spotify.bridgeError {
                    Text(failed).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text("Spotify")
        } footer: {
            Text("With your own Spotify bridge the sound plays right here on the iPhone, also over AirPlay; that needs Premium. Enter the bridge's address and key; they stay in this iPhone's keychain.")
        }
        if !spotify.usesBridge {
            Section {
                if spotify.hasWebToken {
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
                Text("Spotify without a Bridge")
            } footer: {
                Text("Spotify plays in its own app and Lampion steers it; that needs Premium. Create an app at developer.spotify.com, add \(SpotifyLink.redirectURI) as redirect URI and enter its client ID here.")
            }
        }
    }

    private func save() async {
        checking = true
        defer { checking = false }
        if await model.spotify.saveBridge(address: address, key: key) {
            key = ""
            model.music.clear()
        }
    }
}

/// The bridge waits for an account: the code to enter at Spotify's pairing page.
private struct PairingRow: View {
    let pairing: SpotifyBridge.PairingCode

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pair the bridge with your Spotify account: open the page below and enter this code.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(verbatim: pairing.code)
                .font(.title2.monospaced().weight(.semibold))
                .textSelection(.enabled)
            if let url = URL(string: pairing.url) {
                Link(destination: url) {
                    Text(verbatim: url.host() ?? pairing.url)
                }
            }
        }
        .padding(.vertical, 4)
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
