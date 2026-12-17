import SwiftUI
import LauschLoungeKit

/// ListenBrainz with a token, Last.fm with name and password where the app carries a Last.fm key.
struct ListeningServicesSection: View {
    @Environment(AppModel.self) private var model
    @State private var token = ""
    @State private var user = ""
    @State private var password = ""
    @State private var message: String?
    @State private var lastFMMessage: String?
    @State private var checking = false

    var body: some View {
        let services = model.listeningServices
        Section {
            if let name = services.listenBrainzUser {
                LabeledContent {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } label: {
                    Text(verbatim: name)
                }
                Button("Disconnect", role: .destructive) { services.disconnectListenBrainz() }
            } else {
                SecureField("User Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task {
                        checking = true
                        message = await services.connectListenBrainz(token: token)
                        if message == nil { token = "" }
                        checking = false
                    }
                } label: {
                    HStack {
                        Text("Check and Save")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(token.isEmpty || checking)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
        } header: {
            Text(verbatim: "ListenBrainz")
        } footer: {
            Text("Every track heard goes to your ListenBrainz profile, from every server. The token is on your profile page under Settings; it stays in this device's keychain.")
        }
        if services.offersLastFM {
            Section {
                if let name = services.lastFMUser {
                    LabeledContent {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    } label: {
                        Text(verbatim: name)
                    }
                    Button("Disconnect", role: .destructive) { services.disconnectLastFM() }
                } else {
                    TextField("User Name", text: $user)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                    Button {
                        Task {
                            checking = true
                            lastFMMessage = await services.connectLastFM(user: user, password: password)
                            if lastFMMessage == nil { password = "" }
                            checking = false
                        }
                    } label: {
                        HStack {
                            Text("Sign In")
                            if checking { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(user.isEmpty || password.isEmpty || checking)
                    if let lastFMMessage {
                        Text(lastFMMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            } header: {
                Text(verbatim: "Last.fm")
            } footer: {
                Text("Every track heard is scrobbled to Last.fm. Listen Lounge keeps only the session, not the password.")
            }
        }
    }
}
