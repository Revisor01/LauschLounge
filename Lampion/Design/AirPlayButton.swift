import SwiftUI
import AVKit
import Combine

/// The AirPlay symbol at the size of the other icons; the system picker lies invisibly on top and takes the tap.
struct AirPlayButton: View {
    /// The app's tint instead of the given style, as toolbar buttons use it.
    var usesTint = false
    @State private var elsewhere = AirPlayButton.playsElsewhere()

    var body: some View {
        Image(systemName: "airplay.audio")
            .foregroundStyle(elsewhere ? AnyShapeStyle(Theme.accent) : usesTint ? AnyShapeStyle(.tint) : AnyShapeStyle(.foreground))
            .overlay {
                // The picker draws its own small glyph, so it stays nearly transparent yet still receives touches.
                RoutePicker().opacity(0.02)
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
                elsewhere = Self.playsElsewhere()
            }
    }

    private static func playsElsewhere() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }
}

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}
