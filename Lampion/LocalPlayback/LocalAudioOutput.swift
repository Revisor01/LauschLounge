import AVFoundation
import LampionKit

/// Plays what the server streams: an audio engine that pulls from the playout queue on the audio thread.
/// The connection fills and empties the queue itself; this side only runs the engine.
@MainActor
final class LocalAudioOutput {
    /// Seconds of audio the queue can hold; the server is told a smaller byte budget.
    nonisolated static let bufferSeconds = 8.0

    let queue = SendspinPlayoutQueue()
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private var format: SendspinAudioFormat?
    private var wantsPlayback = false
    private var level = 100
    private var muted = false
    private var held = false
    private var observers: [NSObjectProtocol] = []

    init() {
        // After a route change the engine stops itself and has to be wired again.
        observers.append(NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.restartAfterConfigurationChange() }
        })
    }

    var isRunning: Bool { engine.isRunning }

    /// Whether the format can be played: 16-bit PCM with one or two channels.
    static func supports(_ format: SendspinAudioFormat) -> Bool {
        format.codec == "pcm" && format.bitDepth == 16 && (1...2).contains(format.channels) && format.sampleRate >= 8000
    }

    /// Takes the audio session and starts pulling audio in the given format.
    func start(format next: SendspinAudioFormat) throws {
        guard Self.supports(next) else { throw MAError.unexpectedResponse }
        try activate()
        held = false
        applyVolume()
        if format != next || source == nil {
            engine.stop()
            if let source { engine.detach(source) }
            guard let audioFormat = AVAudioFormat(standardFormatWithSampleRate: Double(next.sampleRate), channels: 2) else {
                throw MAError.unexpectedResponse
            }
            let node = Self.makeSource(format: audioFormat, queue: queue)
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: audioFormat)
            source = node
            format = next
        }
        wantsPlayback = true
        refreshLatency()
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    /// Claims the audio session ahead of the stream, so the system keeps the app running until audio arrives.
    func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }

    /// Silences the output at once; the server's pause takes longer than the buffer lasts.
    func hold() {
        held = true
        applyVolume()
    }

    /// Ends a hold when the server replaced what was buffered.
    func release() {
        held = false
        applyVolume()
    }

    /// Stops pulling audio but keeps the audio session, so the lock screen controls stay.
    func pause() {
        wantsPlayback = false
        engine.pause()
    }

    /// Stops and gives the audio session back to other apps.
    func stop() {
        wantsPlayback = false
        engine.stop()
        queue.release()
        if let source { engine.detach(source) }
        source = nil
        format = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Volume 0–100 is perceived loudness; the gain follows the curve the protocol recommends.
    func setVolume(_ level: Int, muted: Bool) {
        self.level = max(0, min(100, level))
        self.muted = muted
        applyVolume()
    }

    private func applyVolume() {
        engine.mainMixerNode.outputVolume = muted || held ? 0 : Float(pow(Double(level) / 100, 1.5))
    }

    /// The time between the engine handing over a frame and the speaker playing it changes with the route.
    func refreshLatency() {
        queue.setOutputLatency(micros: Int64(AVAudioSession.sharedInstance().outputLatency * 1_000_000))
    }

    private func restartAfterConfigurationChange() {
        refreshLatency()
        guard wantsPlayback, let format, !engine.isRunning else { return }
        if let source, let audioFormat = AVAudioFormat(standardFormatWithSampleRate: Double(format.sampleRate), channels: 2) {
            engine.connect(source, to: engine.mainMixerNode, format: audioFormat)
        }
        engine.prepare()
        try? engine.start()
    }

    /// Built outside the main actor, because the render block runs on the audio thread.
    private nonisolated static func makeSource(format: AVAudioFormat, queue: SendspinPlayoutQueue) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, timestamp, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let left = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let right = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
            let hostTime = timestamp.pointee.mHostTime
            let time = timestamp.pointee.mFlags.contains(.hostTimeValid) && hostTime != 0
                ? SendspinClock.micros(hostTime: hostTime) : SendspinClock.now()
            queue.render(frames: Int(frameCount), outputTime: time, left: left, right: right)
            return noErr
        }
    }
}
