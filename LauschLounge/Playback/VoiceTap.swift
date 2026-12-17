import AVFoundation
import LauschLoungeKit
import MediaToolbox
import os

/// Sits in the audio of one player item: boosts the voice and reports pauses, as the settings ask.
final class VoiceTap: @unchecked Sendable {
    struct Settings: Sendable {
        var boost = false
        var trimSilence = false
    }

    private let settings = OSAllocatedUnfairLock(initialState: Settings())
    /// Called on the main queue whenever a pause begins or ends.
    let onSilence: @Sendable (Bool) -> Void

    // Only touched on the audio thread.
    private var boosts: [VoiceBoost] = []
    private var detector = SilenceDetector()
    private var sampleRate: Double = 44_100
    private var isFloat = false

    init(onSilence: @escaping @Sendable (Bool) -> Void) {
        self.onSilence = onSilence
    }

    func update(_ new: Settings) {
        settings.withLock { $0 = new }
    }

    /// Hangs the tap into the item's first audio track, once its tracks are known.
    @MainActor
    func attach(to item: AVPlayerItem) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in Unmanaged<VoiceTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in
                Unmanaged<VoiceTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                Unmanaged<VoiceTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                    .process(UnsafeMutableAudioBufferListPointer(buffers), frames: Int(framesOut.pointee))
            }
        )
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr,
              let tap else {
            Unmanaged.passUnretained(self).release()
            return
        }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        item.audioMix = mix
    }

    private func prepare(_ format: AudioStreamBasicDescription) {
        sampleRate = format.mSampleRate
        isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let channels = Int(format.mChannelsPerFrame) * (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 ? 1 : 0)
        boosts = Array(repeating: VoiceBoost(sampleRate: sampleRate), count: max(1, channels))
    }

    private func process(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        guard isFloat, frames > 0 else { return }
        let now = settings.withLock { $0 }
        if now.trimSilence {
            var loudest: Float = 0
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)
                loudest = max(loudest, SilenceDetector.rms(samples))
            }
            if detector.feed(rms: loudest, seconds: Double(frames) / sampleRate) {
                let silent = detector.isSilent
                DispatchQueue.main.async { [onSilence] in onSilence(silent) }
            }
        } else if detector.isSilent {
            detector = SilenceDetector()
            DispatchQueue.main.async { [onSilence] in onSilence(false) }
        }
        guard now.boost else { return }
        for (index, buffer) in buffers.enumerated() {
            guard let data = buffer.mData else { continue }
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            if boosts.count <= index { boosts.append(VoiceBoost(sampleRate: sampleRate)) }
            boosts[index].process(UnsafeMutableBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count))
        }
    }
}
