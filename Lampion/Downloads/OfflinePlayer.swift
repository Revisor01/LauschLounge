import AVFoundation
import Observation
import LampionKit

/// Plays on this iPhone without the server: downloads from their files, followed episodes streamed from their publisher.
@MainActor
@Observable
final class OfflinePlayer {
    private(set) var record: DownloadRecord?
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double?
    private(set) var speed: Double = 1
    /// What plays one after another; a single episode is a queue of one.
    private(set) var queue: [DownloadRecord] = []
    private(set) var index = 0

    /// Where the file of a download lies, or the publisher's address for an episode that streams.
    @ObservationIgnored var fileOf: ((DownloadRecord) -> URL)?
    /// Where an episode in a row picks up; music starts from the top.
    @ObservationIgnored var resumeOf: ((DownloadRecord) -> Double)?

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

    var isMusic: Bool { record?.item.mediaType == .track }
    var hasNext: Bool { index + 1 < queue.count }
    var hasPrevious: Bool { index > 0 }

    func play(_ record: DownloadRecord, file: URL, from seconds: Double) {
        if let current = self.record, current.item.uri == record.item.uri {
            seek(to: seconds)
            resume()
            return
        }
        queue = [record]
        index = 0
        load(record, file: file, from: seconds)
    }

    /// Plays tracks in a row, starting with the one at `start`.
    func play(_ records: [DownloadRecord], startingAt start: Int = 0) {
        guard records.indices.contains(start), let fileOf else { return }
        queue = records
        index = start
        load(records[start], file: fileOf(records[start]), from: startPoint(of: records[start]))
    }

    /// Puts items right after the current one or at the end of the row.
    func enqueue(_ records: [DownloadRecord], next: Bool) {
        let fresh = records.filter { record in !queue.contains { $0.item.uri == record.item.uri } }
        guard !fresh.isEmpty else { return }
        if next { queue.insert(contentsOf: fresh, at: min(index + 1, queue.count)) } else { queue += fresh }
    }

    func next() {
        guard hasNext, let fileOf else { return }
        index += 1
        load(queue[index], file: fileOf(queue[index]), from: startPoint(of: queue[index]))
    }

    private func startPoint(of record: DownloadRecord) -> Double {
        record.item.mediaType == .track ? 0 : resumeOf?(record) ?? 0
    }

    /// Back to the start of the track, or to the one before when it has only just begun.
    func previous() {
        if position > 3 || !hasPrevious { return seek(to: 0) }
        guard let fileOf else { return }
        index -= 1
        load(queue[index], file: fileOf(queue[index]), from: 0)
    }

    private func load(_ record: DownloadRecord, file: URL, from seconds: Double) {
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
        // Long-form routing lets AirPlay 2 speakers take the audio as a whole, like the Podcasts app does.
        try? session.setCategory(.playback, mode: isMusic ? .default : .spokenAudio, policy: .longFormAudio)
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
        queue = []
        index = 0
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
        if hasNext {
            report(finished: true)
            return next()
        }
        isPlaying = false
        if let duration { position = duration }
        report(finished: true)
        onChange?()
    }

    private func report(finished: Bool) {
        // Music keeps no listening position on the server.
        guard let record, !isMusic else { return }
        lastReport = position
        onProgress?(record.item, Int(position.rounded()), finished)
    }
}
