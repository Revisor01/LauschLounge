import AVFoundation
import Observation
import LauschLoungeKit

/// Keeps the playback journal on the device, so a stop while locked can still be read the next day.
@MainActor
@Observable
final class PlaybackRecorder {
    static let shared = PlaybackRecorder()

    private(set) var journal: PlaybackJournal
    private static let key = "playback.journal"

    private init() {
        journal = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(PlaybackJournal.self, from: $0) } ?? PlaybackJournal()
    }

    func note(_ kind: PlaybackJournal.Kind, _ detail: String) {
        journal.note(kind, detail)
        save()
    }

    func clear() {
        journal.clear()
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(journal), forKey: Self.key)
    }

    /// Where the sound goes right now, such as "AirPlay: Wohnzimmer".
    static var route: String {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        guard !outputs.isEmpty else { return "none" }
        return outputs.map { "\($0.portType == .airPlay ? "AirPlay" : $0.portType.rawValue): \($0.portName)" }.joined(separator: ", ")
    }

    static func describe(_ reason: AVAudioSession.RouteChangeReason) -> String {
        switch reason {
        case .newDeviceAvailable: "new device"
        case .oldDeviceUnavailable: "device gone"
        case .categoryChange: "category change"
        case .override: "override"
        case .wakeFromSleep: "wake from sleep"
        case .noSuitableRouteForCategory: "no suitable route"
        case .routeConfigurationChange: "configuration change"
        default: "unknown (\(reason.rawValue))"
        }
    }

    static func describe(_ reason: AVPlayer.WaitingReason?) -> String {
        switch reason {
        case .toMinimizeStalls?: "loading to avoid stalls"
        case .evaluatingBufferingRate?: "checking buffer"
        case .noItemToPlay?: "no item"
        case nil: "unknown"
        case let other?: other.rawValue
        }
    }
}
