import AppIntents
import WidgetKit
import LampionKit

/// Widget kinds shared by app and extension.
enum WidgetKinds {
    static let nowPlaying = "de.godsapp.lampion.now-playing"
    static let playPauseControl = "de.godsapp.lampion.play-pause"
}

/// Runs a transport command for the last chosen speaker without opening the app.
enum PlaybackIntentRunner {
    static func run(_ command: MAClient.QueueCommand) async throws {
        guard let http = AccountStore().httpClient() else { throw IntentFailure.signedOut }
        guard var snapshot = NowPlayingSnapshot.load() else { throw IntentFailure.noSpeaker }
        try await MAClient(sender: http).queue(command, queueId: snapshot.queueId)
        switch command {
        case .play: snapshot.state = .playing
        case .pause, .stop: snapshot.state = .paused
        case .playPause: snapshot.state = snapshot.state == .playing ? .paused : .playing
        case .next, .previous: break
        }
        snapshot.updatedAt = .now
        snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
    }
}

/// Reasons a shortcut or widget button cannot act.
enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case signedOut
    case noSpeaker

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .signedOut: "Open Lampion and sign in to your Music Assistant server."
        case .noSpeaker: "Open Lampion and choose a speaker."
        }
    }
}

/// Plays or pauses the chosen speaker.
struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays or pauses the speaker last chosen in Lampion.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.playPause)
        return .result()
    }
}

/// Skips to the next item.
struct NextTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Track"
    static let description = IntentDescription("Skips to the next item on the speaker last chosen in Lampion.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.next)
        return .result()
    }
}

/// Goes back to the previous item.
struct PreviousTrackIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous Track"
    static let description = IntentDescription("Goes back on the speaker last chosen in Lampion.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.previous)
        return .result()
    }
}

/// Sets playback on or off, for the Control Center toggle.
struct SetPlayingIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Set Playback"

    @Parameter(title: "Playing")
    var value: Bool

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(value ? .play : .pause)
        return .result()
    }
}
