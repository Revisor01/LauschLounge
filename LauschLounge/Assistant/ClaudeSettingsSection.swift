import SwiftUI
import LauschLoungeKit

/// The person's own Claude key and the model the assistant uses.
struct ClaudeSettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""

    var body: some View {
        @Bindable var assistant = app.assistant
        Section {
            SecureField(assistant.hasKey ? String(localized: "Key saved") : "sk-ant-…", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(save)
            if assistant.hasKey {
                Button("Remove Key", role: .destructive) {
                    key = ""
                    assistant.saveKey("")
                }
            }
            Picker("Model", selection: $assistant.model) {
                ForEach(ClaudeModel.allCases) { Text($0.name).tag($0) }
            }
            Link("Create a key in the Claude Console", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
        } header: {
            Text("Claude")
        } footer: {
            Text("With your own API key, Claude finds and plays from your library and puts together a playlist for today: tap the sparkles at the top or in the player. Requests go from this device straight to Anthropic, with your wish, titles from your library and what is playing, and are billed to your account. Opus understands best, Haiku answers fastest and costs least. The key stays in this device's keychain.")
        }
        .onDisappear(perform: save)
    }

    private func save() {
        guard !key.isEmpty else { return }
        app.assistant.saveKey(key)
        key = ""
    }
}
