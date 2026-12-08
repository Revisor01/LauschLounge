import Foundation

/// Makes quiet voices louder and loud ones no louder: a compressor with make-up gain and a ceiling.
public struct VoiceBoost: Sendable {
    /// Level above which the voice is pressed down, as amplitude (about -26 dBFS).
    var threshold: Float = 0.05
    var ratio: Float = 3
    /// About +9 dB after compressing.
    var makeup: Float = 2.8
    var ceiling: Float = 0.89
    private var envelope: Float = 0
    private var attack: Float = 0
    private var release: Float = 0

    public init(sampleRate: Double = 44_100) {
        setSampleRate(sampleRate)
    }

    public mutating func setSampleRate(_ rate: Double) {
        let rate = Float(max(rate, 8_000))
        attack = exp(-1 / (0.005 * rate))
        release = exp(-1 / (0.15 * rate))
    }

    /// Works one channel in place; the envelope carries over to the next buffer.
    public mutating func process(_ samples: UnsafeMutableBufferPointer<Float>) {
        for index in samples.indices {
            let input = samples[index]
            let level = abs(input)
            let coefficient = level > envelope ? attack : release
            envelope = coefficient * envelope + (1 - coefficient) * level
            var gain = makeup
            if envelope > threshold {
                let over = envelope / threshold
                gain *= pow(over, 1 / ratio - 1)
            }
            let output = input * gain
            samples[index] = max(-ceiling, min(ceiling, output))
        }
    }
}

/// Tells speech from pauses by loudness, with patience on both sides so single breaths do not count.
public struct SilenceDetector: Sendable {
    /// Below about -42 dBFS counts as quiet.
    public var threshold: Float = 0.008
    /// Quiet this long before the pause starts counting.
    public var settle: Double = 0.35
    /// Sound this long before the pause ends; short clicks stay part of it.
    public var wake: Double = 0.03
    public private(set) var isSilent = false
    private var quiet: Double = 0
    private var loud: Double = 0

    public init() {}

    /// Takes the loudness of a stretch of audio; returns whether the state changed.
    public mutating func feed(rms: Float, seconds: Double) -> Bool {
        if rms < threshold {
            quiet += seconds
            loud = 0
            if !isSilent, quiet >= settle { isSilent = true; return true }
        } else {
            loud += seconds
            quiet = 0
            if isSilent, loud >= wake { isSilent = false; return true }
        }
        return false
    }

    public static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// How much faster pauses run: double, but never past the player's top speed.
    public static func pauseRate(for speed: Double) -> Double { min(speed * 2, 4) }
}
