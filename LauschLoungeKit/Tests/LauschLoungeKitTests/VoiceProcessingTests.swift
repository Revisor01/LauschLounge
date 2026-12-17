import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Stimme und Pausen")
struct VoiceProcessingTests {
    private func sine(_ amplitude: Float, count: Int = 44_100) -> [Float] {
        (0..<count).map { amplitude * sin(Float($0) * 2 * .pi * 220 / 44_100) }
    }

    private func peak(_ samples: [Float]) -> Float { samples.suffix(samples.count / 2).map(abs).max() ?? 0 }

    @Test func quietVoiceGetsLouderLoudStaysUnderTheCeiling() {
        var boost = VoiceBoost()
        var quiet = sine(0.02)
        quiet.withUnsafeMutableBufferPointer { boost.process($0) }
        #expect(peak(quiet) > 0.05)

        var loud = VoiceBoost()
        var strong = sine(0.95)
        strong.withUnsafeMutableBufferPointer { loud.process($0) }
        #expect(peak(strong) <= 0.89)
        #expect(peak(strong) > 0.3)
    }

    @Test func differencesShrink() {
        var a = VoiceBoost(), b = VoiceBoost()
        var soft = sine(0.1), hard = sine(0.4)
        soft.withUnsafeMutableBufferPointer { a.process($0) }
        hard.withUnsafeMutableBufferPointer { b.process($0) }
        #expect(peak(hard) / peak(soft) < 4 * 0.7)
    }

    @Test func pauseStartsAfterSettlingAndEndsOnSound() {
        var detector = SilenceDetector()
        #expect(detector.feed(rms: 0.001, seconds: 0.2) == false)
        #expect(detector.isSilent == false)
        #expect(detector.feed(rms: 0.001, seconds: 0.2) == true)
        #expect(detector.isSilent)
        #expect(detector.feed(rms: 0.2, seconds: 0.01) == false)
        #expect(detector.isSilent)
        #expect(detector.feed(rms: 0.2, seconds: 0.03) == true)
        #expect(detector.isSilent == false)
    }

    @Test func aBreathIsNoPause() {
        var detector = SilenceDetector()
        _ = detector.feed(rms: 0.001, seconds: 0.3)
        _ = detector.feed(rms: 0.1, seconds: 0.02)
        #expect(detector.feed(rms: 0.001, seconds: 0.3) == false)
        #expect(detector.isSilent == false)
    }

    @Test func rmsAndPauseRate() {
        let ones: [Float] = [1, -1, 1, -1]
        #expect(ones.withUnsafeBufferPointer { SilenceDetector.rms($0) } == 1)
        #expect(SilenceDetector.pauseRate(for: 1) == 2)
        #expect(SilenceDetector.pauseRate(for: 2.5) == 4)
    }
}
