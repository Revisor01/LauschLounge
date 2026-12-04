import MediaPlayer
import SwiftUI

/// The system's own volume slider; it moves whatever plays, the iPhone or an AirPlay speaker.
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.showsVolumeSlider = true
        return view
    }

    func updateUIView(_ view: MPVolumeView, context: Context) {}
}
