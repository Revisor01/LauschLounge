import AVFoundation
import Observation
import LampionKit

/// Plays a downloaded episode from its file on this iPhone, without the server.
@MainActor
@Observable
final class OfflinePlayer {
    private(set) var record: DownloadRecord?
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double?
    private(set) var speed: Double = 1

    /// Called with what was heard: the item, the second reached and whether it ended.
    @ObservationIgnored var onProgress: ((MediaItem, Int, Bool) -> Void)?
    /// Called when the state the lock screen shows changes.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var lastReport: Double = -1

    /// How often a running episode reports its position, so a crash loses little.
    private static let reportEvery: Double = 15

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.ticked(time.seconds) }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            Task { @MainActor in self?.statusChanged(playing) }
        }
    }

    var isActive: Bool { record != nil }

    func play(_ record: DownloadRecord, file: URL, from seconds: Double) {
        if let current = self.record, current.fileName == record.fileName {
            seek(to: seconds)
            resume()
            return
        }
        report(finished: false)
        self.record = record
        let item = AVPlayerItem(url: file)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        }
        player.replaceCurrentItem(with: item)
        duration = record.item.duration
        position = max(0, seconds)
        lastReport = -1
        Task { [weak self] in
            if let length = try? await item.asset.load(.duration).seconds, length.isFinite, length > 0 { self?.duration = length }
        }
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
        resume()
    }

    func resume() {
        guard record != nil else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio)
        try? session.setActive(true)
        player.playImmediately(atRate: Float(speed))
        isPlaying = true
        onChange?()
    }

    func pause() {
        player.pause()
        isPlaying = false
        report(finished: false)
        onChange?()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, (duration ?? .greatestFiniteMagnitude) - 1))
        position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        report(finished: false)
        onChange?()
    }

    func skip(_ seconds: Int) {
        seek(to: position + Double(seconds))
    }

    func setSpeed(_ value: Double) {
        speed = value
        if isPlaying { player.rate = Float(value) }
        onChange?()
    }

    /// Ends offline playback, keeping where it stopped.
    func stop() {
        guard record != nil else { return }
        player.pause()
        report(finished: false)
        player.replaceCurrentItem(with: nil)
        record = nil
        isPlaying = false
        onChange?()
    }

    private func ticked(_ seconds: Double) {
        guard record != nil, seconds.isFinite else { return }
        position = seconds
        if isPlaying, abs(seconds - lastReport) >= Self.reportEvery { report(finished: false) }
    }

    private func statusChanged(_ playing: Bool) {
        // A call or another app pausing us shows here; the person's own pause has set the flag already.
        guard record != nil, isPlaying, !playing, player.timeControlStatus == .paused else { return }
        isPlaying = false
        report(finished: false)
        onChange?()
    }

    private func ended() {
        isPlaying = false
        if let duration { position = duration }
        report(finished: true)
        onChange?()
    }

    private func report(finished: Bool) {
        guard let record else { return }
        lastReport = position
        onProgress?(record.item, Int(position.rounded()), finished)
    }
}
