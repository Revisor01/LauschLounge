import SwiftUI
import LauschLoungeKit

/// How music plays and loads.
enum MusicSetting {
    static let loudnessKey = "music.loudness"
    static let smallerDownloadsKey = "music.smallerDownloads"
    static let autoplayKey = "music.autoplay"
    /// The transcoder ignores the asked bitrate; measured output lay between 130 and 220 kbit/s.
    static let transcodedBytesPerSecond = 22_000.0

    /// On unless switched off, as in Plexamp.
    static var autoplay: Bool { ActiveProfile.defaults.object(forKey: autoplayKey) as? Bool ?? true }
    static var smallerDownloads: Bool { ActiveProfile.defaults.bool(forKey: smallerDownloadsKey) }
    /// Seconds two tracks overlap; 0 switches the fade off.
    static var crossfade: Int { ActiveProfile.defaults.integer(forKey: Crossfade.key) }

    /// On unless switched off, as in Plexamp.
    static var evensLoudness: Bool { ActiveProfile.defaults.object(forKey: loudnessKey) as? Bool ?? true }
}

struct MusicSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(MusicSetting.loudnessKey, store: ActiveProfile.defaults) private var evensLoudness = true
    @AppStorage(MusicSetting.smallerDownloadsKey, store: ActiveProfile.defaults) private var smallerDownloads = false
    @AppStorage(MusicSetting.autoplayKey, store: ActiveProfile.defaults) private var autoplay = true
    @AppStorage(AppModel.lrclibKey, store: ActiveProfile.defaults) private var lrclib = true
    @AppStorage(Crossfade.key, store: ActiveProfile.defaults) private var crossfade = 0

    var body: some View {
        Form {
            Section {
                Toggle("Even Loudness", isOn: $evensLoudness)
                    .onChange(of: evensLoudness) { model.player.applyVolume() }
            } footer: {
                Text("Loud tracks play quieter, so albums sound about equally loud. An album keeps its own balance. Needs the server to have analyzed the music.")
            }
            Section {
                Picker("Crossfade", selection: $crossfade) {
                    ForEach(Crossfade.choices, id: \.self) { seconds in
                        if seconds == 0 { Text("Off").tag(seconds) } else { Text("\(seconds) s").tag(seconds) }
                    }
                }
            } footer: {
                Text("The end of a track fades into the start of the next. Only between tracks that follow by themselves, not within an album, and not for audiobooks or podcasts.")
            }
            Section {
                Toggle("Autoplay", isOn: $autoplay)
            } footer: {
                Text("When the queue ends, similar tracks from your library play on. Not while repeat is on.")
            }
            Section {
                Picker("Download Quality", selection: $smallerDownloads) {
                    Text("Original").tag(false)
                    Text("Smaller (MP3)").tag(true)
                }
            } footer: {
                Text("Smaller downloads are converted by the server and need less space, depending on the track a fifth to a half. Tracks already downloaded stay as they are.")
            }
            Section {
                Toggle("Lyrics from LRCLIB", isOn: $lrclib)
            } header: {
                Text("Lyrics")
            } footer: {
                Text("Lyrics come from Plex first. Where Plex has none, artist, title, album and length of the song go to the free LRCLIB collection, only when you open the lyrics.")
            }
            ListeningServicesSection()
        }
        .navigationTitle("Music")
        .navigationBarTitleDisplayMode(.inline)
    }
}
