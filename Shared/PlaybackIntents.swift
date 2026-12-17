import AppIntents
import WidgetKit
import LauschLoungeKit

/// Widget kinds shared by app and extension.
enum WidgetKinds {
    static let nowPlaying = "de.godsapp.lampion.now-playing"
    static let playPauseControl = "de.godsapp.lampion.play-pause"
}

/// What a button or shortcut asks the player to do.
enum TransportCommand: Sendable {
    case play, pause, playPause, stop, next, previous
}

/// Hands transport commands to the player; audio intents run inside the app, where the handler is set.
enum PlaybackIntentRunner {
    @MainActor static var handler: ((TransportCommand) -> Void)?

    static func run(_ command: TransportCommand) async throws {
        let handled = await MainActor.run { () -> Bool in
            guard let handler else { return false }
            handler(command)
            return true
        }
        guard handled else { throw IntentFailure.notRunning }
        guard var snapshot = NowPlayingSnapshot.load() else { return }
        switch command {
        case .play: snapshot.state = .playing
        case .pause, .stop: snapshot.state = .paused
        case .playPause: snapshot.state = snapshot.state == .playing ? .paused : .playing
        case .next, .previous: break
        }
        snapshot.updatedAt = .now
        snapshot.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        if #available(iOS 18, *) {
            ControlCenter.shared.reloadControls(ofKind: WidgetKinds.playPauseControl)
        }
    }
}

/// Reasons a shortcut or widget button cannot act.
enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case notRunning

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notRunning: "Open Listen Lounge and play something first."
        }
    }
}

/// Plays or pauses.
struct PlayPauseIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause"
    static let description = IntentDescription("Plays or pauses what Listen Lounge plays.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.playPause)
        return .result()
    }
}

/// Skips to the next item.
struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Track"
    static let description = IntentDescription("Skips to the next item in Listen Lounge.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.next)
        return .result()
    }
}

/// Goes back to the previous item.
struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous Track"
    static let description = IntentDescription("Goes back in Listen Lounge.")

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(.previous)
        return .result()
    }
}

/// Sets playback on or off, for the Control Center toggle.
struct SetPlayingIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Set Playback"

    @Parameter(title: "Playing")
    var value: Bool

    func perform() async throws -> some IntentResult {
        try await PlaybackIntentRunner.run(value ? .play : .pause)
        return .result()
    }
}
