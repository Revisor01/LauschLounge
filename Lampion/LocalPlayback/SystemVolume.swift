import AVFoundation
import MediaPlayer
import UIKit

/// The iPhone's own volume, the one the side buttons change; playback here has no second volume on top.
@MainActor
@Observable
final class SystemVolume {
    /// 0–100, as the server counts volume.
    private(set) var level: Int

    @ObservationIgnored var onChange: ((Int) -> Void)?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    @ObservationIgnored private let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 1, height: 1))

    init() {
        level = Self.read()
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in self?.received(value) }
        }
    }

    /// Reads the volume again; the system only reports changes while the audio session is active.
    func refresh() {
        received(AVAudioSession.sharedInstance().outputVolume)
    }

    /// Apps can set the system volume only through the system's own volume slider.
    func set(_ wanted: Int) {
        let clamped = max(0, min(100, wanted))
        attachVolumeView()
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        level = clamped
        slider.setValue(Float(clamped) / 100, animated: false)
        slider.sendActions(for: .valueChanged)
    }

    private func received(_ value: Float) {
        let next = Int((value * 100).rounded())
        guard next != level else { return }
        level = next
        onChange?(next)
    }

    /// The slider only acts while its view is in a window; it stays off screen.
    private func attachVolumeView() {
        guard volumeView.window == nil else { return }
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        volumeView.alpha = 0.01
        window?.addSubview(volumeView)
    }

    private static func read() -> Int {
        Int((AVAudioSession.sharedInstance().outputVolume * 100).rounded())
    }
}
