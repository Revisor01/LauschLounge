import SwiftUI
import LampionKit

/// How music plays and loads.
enum MusicSetting {
    static let loudnessKey = "music.loudness"
    static let smallerDownloadsKey = "music.smallerDownloads"
    static let autoplayKey = "music.autoplay"
    static let showsSpotifyKey = "music.showsSpotify"
    /// The transcoder ignores the asked bitrate; measured output lay between 130 and 220 kbit/s.
    static let transcodedBytesPerSecond = 22_000.0

    /// On unless switched off, as in Plexamp.
    static var autoplay: Bool { UserDefaults.standard.object(forKey: autoplayKey) as? Bool ?? true }
    /// On unless switched off; Spotify stays connected either way.
    static var showsSpotify: Bool { UserDefaults.standard.object(forKey: showsSpotifyKey) as? Bool ?? true }
    static var smallerDownloads: Bool { UserDefaults.standard.bool(forKey: smallerDownloadsKey) }

    /// On unless switched off, as in Plexamp.
    static var evensLoudness: Bool { UserDefaults.standard.object(forKey: loudnessKey) as? Bool ?? true }
}

struct MusicSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(MusicSetting.loudnessKey) private var evensLoudness = true
    @AppStorage(MusicSetting.smallerDownloadsKey) private var smallerDownloads = false
    @AppStorage(MusicSetting.autoplayKey) private var autoplay = true
    @AppStorage(MusicSetting.showsSpotifyKey) private var showsSpotify = true

    var body: some View {
        Form {
            Section {
                Toggle("Even Loudness", isOn: $evensLoudness)
                    .onChange(of: evensLoudness) { model.player.applyVolume() }
            } footer: {
                Text("Loud tracks play quieter, so albums sound about equally loud. An album keeps its own balance. Needs Plex to have analysed the music.")
            }
            Section {
                Toggle("Autoplay", isOn: $autoplay)
            } footer: {
                Text("When the queue ends, similar tracks from your Plex library play on. Not while repeat is on.")
            }
            Section {
                Toggle("Spotify in Results", isOn: $showsSpotify)
            } footer: {
                Text("Search and artist pages also show what Spotify has, marked with its logo. Spotify stays connected either way.")
            }
            Section {
                Picker("Download Quality", selection: $smallerDownloads) {
                    Text("Original").tag(false)
                    Text("Smaller (MP3)").tag(true)
                }
            } footer: {
                Text("Smaller downloads are converted by the Plex server and need less space, depending on the track a fifth to a half. Tracks already downloaded stay as they are.")
            }
        }
        .navigationTitle("Music")
        .navigationBarTitleDisplayMode(.inline)
    }
}
