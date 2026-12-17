import MediaPlayer
import UIKit
import LauschLoungeKit

/// Lock screen and Control Center: shows what plays on this iPhone and passes the buttons on.
@MainActor
final class NowPlayingCenter {
    enum Command {
        case play, pause, toggle, next, previous
        case skip(Int)
        case seek(Double)
    }

    /// What the lock screen shows; equal states are not sent twice.
    struct State: Equatable {
        var title: String
        var subtitle: String
        var artwork: URL?
        var duration: Double?
        var elapsed: Double
        var isPlaying: Bool
        var isSpokenWord: Bool
        var rate: Double = 1
        var scrubbable = true
    }

    var handler: ((Command) -> Void)?
    private var registered = false
    private var targets: [(MPRemoteCommand, Any)] = []
    private var state: State?
    private var artwork: (url: URL, item: MPMediaItemArtwork)?
    private var artworkTask: Task<Void, Never>?

    /// Shows the state; nil clears the lock screen.
    func update(_ next: State?, token: (URL) -> String?) {
        guard let next else {
            guard state != nil else { return }
            state = nil
            artworkTask?.cancel()
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        register()
        // The system advances the position itself, so small steps of the clock are not worth a write.
        if let state, state.isPlaying == next.isPlaying, state.title == next.title, state.subtitle == next.subtitle,
           state.artwork == next.artwork, state.duration == next.duration, state.isSpokenWord == next.isSpokenWord,
           state.rate == next.rate, state.scrubbable == next.scrubbable, abs(state.elapsed - next.elapsed) < 2 { return }
        state = next
        publish()
        configureCommands(spokenWord: next.isSpokenWord, seekable: (next.duration ?? 0) > 0 && next.scrubbable)
        guard let url = next.artwork, artwork?.url != url else { return }
        artworkTask?.cancel()
        let token = token(url)
        artworkTask = Task { [weak self] in
            guard let image = await ArtworkLoader.shared.image(for: url, token: token), !Task.isCancelled else { return }
            self?.artwork = (url, Self.makeArtwork(image))
            self?.publish()
        }
    }

    /// Keeps the item on the lock screen but stops its clock, for when the player is gone for a while.
    func markPaused() {
        guard var paused = state, paused.isPlaying else { return }
        paused.isPlaying = false
        state = paused
        publish()
    }

    private func publish() {
        guard let state else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: state.title,
            MPMediaItemPropertyArtist: state.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: state.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: state.isPlaying ? state.rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: state.rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if let duration = state.duration, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        } else {
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }
        if let artwork, artwork.url == state.artwork { info[MPMediaItemPropertyArtwork] = artwork.item }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// The system asks for the image on its own queue, so the closure must not belong to the main actor.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func configureCommands(spokenWord: Bool, seekable: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = !spokenWord
        center.previousTrackCommand.isEnabled = !spokenWord
        center.skipForwardCommand.isEnabled = spokenWord
        center.skipBackwardCommand.isEnabled = spokenWord
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: SkipSetting.forward)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: SkipSetting.back)]
        center.changePlaybackPositionCommand.isEnabled = seekable
    }

    private func register() {
        guard !registered else { return }
        registered = true
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .toggle }
        add(center.nextTrackCommand) { _ in .next }
        add(center.previousTrackCommand) { _ in .previous }
        add(center.skipForwardCommand) { event in .skip(Int((event as? MPSkipIntervalCommandEvent)?.interval ?? 30)) }
        add(center.skipBackwardCommand) { event in .skip(-Int((event as? MPSkipIntervalCommandEvent)?.interval ?? 15)) }
        add(center.changePlaybackPositionCommand) { event in
            (event as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) }
        }
    }

    private func add(_ command: MPRemoteCommand, _ make: @escaping @Sendable (MPRemoteCommandEvent) -> Command?) {
        let target = command.addTarget { [weak self] event in
            guard let value = make(event) else { return .commandFailed }
            Task { @MainActor in self?.handler?(value) }
            return .success
        }
        targets.append((command, target))
    }

    /// Hands the buttons back, for when another profile's player takes over.
    func unregister() {
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        registered = false
    }
}
