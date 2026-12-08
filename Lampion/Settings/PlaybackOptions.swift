import SwiftUI
import LampionKit

/// Choices for audiobooks and podcasts beyond speed and skipping, kept per profile.
enum PlaybackOption {
    static let chapterClockKey = "playback.chapterClock"
    static let lockRemainingKey = "playback.lockRemaining"
    static let lockScrubberKey = "playback.lockScrubber"
    static let keepAwakeKey = "playback.keepAwake"
    static let autoRewindKey = "playback.autoRewind"
    static let interruptionRewindKey = "playback.interruptionRewind"
    static let skipAccelerationKey = "playback.skipAcceleration"
    static let sleepFadeKey = "playback.sleepFade"
    static let sleepRestartKey = "playback.sleepRestart"
    static let voiceBoostKey = "playback.voiceBoost"
    static let trimSilenceKey = "playback.trimSilence"

    static let interruptionChoices = 0...30

    static var chapterClock: Bool { flag(chapterClockKey, false) }
    static var lockRemaining: Bool { flag(lockRemainingKey, true) }
    static var lockScrubber: Bool { flag(lockScrubberKey, true) }
    static var keepAwake: Bool { flag(keepAwakeKey, false) }
    static var autoRewind: Bool { flag(autoRewindKey, true) }
    static var interruptionRewind: Int { ActiveProfile.defaults.object(forKey: interruptionRewindKey) as? Int ?? 4 }
    static var skipAcceleration: Bool { flag(skipAccelerationKey, true) }
    static var sleepFade: Bool { flag(sleepFadeKey, true) }
    static var sleepRestart: Bool { flag(sleepRestartKey, false) }
    static var voiceBoost: Bool { flag(voiceBoostKey, false) }
    static var trimSilence: Bool { flag(trimSilenceKey, false) }

    private static func flag(_ key: String, _ fallback: Bool) -> Bool {
        ActiveProfile.defaults.object(forKey: key) as? Bool ?? fallback
    }
}

/// Keeps the screen on while the player is open and the device charges, for an iPad on the wall.
@MainActor
final class KeepAwake {
    static let shared = KeepAwake()

    var playerVisible = false { didSet { apply() } }
    private var observer: NSObjectProtocol?

    private init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        observer = NotificationCenter.default.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeepAwake.shared.apply() }
        }
    }

    func apply() {
        let state = UIDevice.current.batteryState
        let charging = state == .charging || state == .full
        UIApplication.shared.isIdleTimerDisabled = PlaybackOption.keepAwake && playerVisible && charging
    }
}

/// Lock screen, stepping back, skipping and the sleep timer for audiobooks and podcasts.
struct PlaybackOptionsView: View {
    @AppStorage(PlaybackOption.chapterClockKey, store: ActiveProfile.defaults) private var chapterClock = false
    @AppStorage(PlaybackOption.lockRemainingKey, store: ActiveProfile.defaults) private var lockRemaining = true
    @AppStorage(PlaybackOption.lockScrubberKey, store: ActiveProfile.defaults) private var lockScrubber = true
    @AppStorage(PlaybackOption.keepAwakeKey, store: ActiveProfile.defaults) private var keepAwake = false
    @AppStorage(PlaybackOption.autoRewindKey, store: ActiveProfile.defaults) private var autoRewind = true
    @AppStorage(PlaybackOption.interruptionRewindKey, store: ActiveProfile.defaults) private var interruptionRewind = 4
    @AppStorage(PlaybackOption.skipAccelerationKey, store: ActiveProfile.defaults) private var skipAcceleration = true
    @AppStorage(PlaybackOption.sleepFadeKey, store: ActiveProfile.defaults) private var sleepFade = true
    @AppStorage(PlaybackOption.sleepRestartKey, store: ActiveProfile.defaults) private var sleepRestart = false
    @AppStorage(PlaybackOption.voiceBoostKey, store: ActiveProfile.defaults) private var voiceBoost = false
    @AppStorage(PlaybackOption.trimSilenceKey, store: ActiveProfile.defaults) private var trimSilence = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                Toggle("Use Chapter Time", isOn: $chapterClock)
                Toggle("Time Left on Lock Screen", isOn: $lockRemaining)
                Toggle("Slider on Lock Screen", isOn: $lockScrubber)
            } header: {
                Text("Time")
            } footer: {
                Text("Chapter time shows the chapter playing in the player, on the lock screen and in CarPlay instead of the whole book. Without the slider on the lock screen, nobody jumps by accident.")
            }
            Section {
                Toggle("Voice Boost", isOn: $voiceBoost)
                Toggle("Shorten Pauses", isOn: $trimSilence)
            } header: {
                Text("Sound")
            } footer: {
                Text("Voice boost makes quiet voices louder and loud ones no louder, good in the car or with noise around. Shortened pauses run at double speed, so nothing is cut out.")
            }
            .onChange(of: voiceBoost) { model.player.applyVoiceSettings() }
            .onChange(of: trimSilence) { model.player.applyVoiceSettings() }
            Section {
                Toggle("Step Back When Resuming", isOn: $autoRewind)
                Stepper(value: $interruptionRewind, in: PlaybackOption.interruptionChoices) {
                    LabeledContent("After Interruptions") { Text("\(interruptionRewind) s") }
                }
            } header: {
                Text("Stepping Back")
            } footer: {
                Text("After a pause it goes back a little, the longer the pause the further, up to half a minute. Paused close to a chapter's start, it goes on from that start. After a call, Siri or directions it goes back the seconds set here.")
            }
            Section {
                Toggle("Skip Further on Quick Taps", isOn: $skipAcceleration)
            } footer: {
                Text("Tapping skip several times in a row reaches further each time.")
            }
            Section {
                Toggle("Fade Out", isOn: $sleepFade)
                Toggle("Restart Sleep Timer", isOn: $sleepRestart)
            } header: {
                Text("Sleep Timer")
            } footer: {
                Text("Fading out lowers the volume over the last seconds. A sleep timer that ran out starts again when playback goes on within five minutes.")
            }
            Section {
                Toggle("Keep Screen On While Charging", isOn: $keepAwake)
            } footer: {
                Text("While the device charges and the player is open, the screen does not lock.")
            }
        }
        .navigationTitle("Playback Options")
        .onChange(of: keepAwake) { KeepAwake.shared.apply() }
    }
}
