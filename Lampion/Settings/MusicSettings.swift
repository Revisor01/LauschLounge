import SwiftUI
import LampionKit

/// How music plays: even loudness and more to come.
enum MusicSetting {
    static let loudnessKey = "music.loudness"

    /// On unless switched off, as in Plexamp.
    static var evensLoudness: Bool { UserDefaults.standard.object(forKey: loudnessKey) as? Bool ?? true }
}

struct MusicSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(MusicSetting.loudnessKey) private var evensLoudness = true

    var body: some View {
        Form {
            Section {
                Toggle("Even Loudness", isOn: $evensLoudness)
                    .onChange(of: evensLoudness) { model.player.applyVolume() }
            } footer: {
                Text("Loud tracks play quieter, so albums sound about equally loud. An album keeps its own balance. Needs Plex to have analysed the music.")
            }
        }
        .navigationTitle("Music")
        .navigationBarTitleDisplayMode(.inline)
    }
}
