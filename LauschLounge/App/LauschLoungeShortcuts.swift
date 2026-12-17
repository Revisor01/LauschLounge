import AppIntents

/// Siri phrases for the playback intents.
struct LauschLoungeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayPauseIntent(),
            phrases: ["Play or pause \(.applicationName)", "Pause \(.applicationName)"],
            shortTitle: "Play or Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: NextTrackIntent(),
            phrases: ["Next track in \(.applicationName)"],
            shortTitle: "Next Track",
            systemImageName: "forward.fill"
        )
    }
}
