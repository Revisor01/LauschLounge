import SwiftUI
import LauschLoungeKit

/// First run: what Lausch Lounge is, then the sources to connect; each can wait for Settings.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "light.cylindrical.ceiling")
                            .font(.system(size: 44, weight: .light))
                            .foregroundStyle(Theme.accent)
                        Text("Listen Lounge")
                            .font(.largeTitle.bold())
                        Text("Your music, audiobooks, podcasts and radio in one app, on this device and over AirPlay.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)
                PlexSettingsSection()
                SubsonicSettingsSection()
                JellyfinSettingsSection()
                AudiobookshelfSettingsSection()
                TabSettingsSection()
                Section {
                    Button {
                        model.isSetUp = true
                    } label: {
                        Text("Start").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.fill)
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                } footer: {
                    Text("Podcasts and radio need no account. Sources can be added later in Settings.")
                }
            }
        }
    }
}
