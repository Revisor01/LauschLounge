import SafariServices
import SwiftUI
import LampionKit

/// Plex sign-in for downloading music: the person confirms at plex.tv, Lampion never sees the password.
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
                Button("Sign Out of Plex", role: .destructive) { plex.signOut() }
            } else {
                Button {
                    model.startPlexSignIn()
                } label: {
                    HStack {
                        Label("Sign In with Plex", systemImage: "person.crop.circle.badge.checkmark")
                        if case .waiting = plex.signIn { Spacer(); ProgressView() }
                    }
                }
                if case .failed(let reason) = plex.signIn {
                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text("Plex")
        } footer: {
            Text("To download music onto this iPhone, Lampion fetches it straight from your Plex server, because Music Assistant only streams it. You sign in at plex.tv; the token stays in this iPhone's keychain.")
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

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(Theme.accent)
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
