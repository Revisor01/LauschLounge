import SwiftUI
import AVKit
import Combine

/// The speaker picker of the system behind a symbol of our own; the whole button opens it, an optional title included.
struct AirPlayButton: View {
    /// The app's tint instead of the given style, as toolbar buttons use it.
    var usesTint = false
    var title: LocalizedStringKey?
    @State private var elsewhere = AirPlayButton.playsElsewhere()
    @State private var picker = RoutePickerHost()

    var body: some View {
        Button {
            picker.present()
        } label: {
            VStack(spacing: 3) {
                // The older name, since the newer one only exists from iOS 18.
                Image(systemName: "airplayaudio")
                    .foregroundStyle(elsewhere ? AnyShapeStyle(Theme.accent) : usesTint ? AnyShapeStyle(.tint) : AnyShapeStyle(.foreground))
                    .frame(height: title == nil ? nil : 26)
                if let title { Text(title).font(.caption2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The system picker has to be in the window to present its list; it stays out of sight.
        .background { RoutePicker(host: picker).frame(width: 1, height: 1).opacity(0.02).accessibilityHidden(true) }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            elsewhere = Self.playsElsewhere()
        }
    }

    private static func playsElsewhere() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }
}

/// Holds the system picker, so a button of our own can open it.
@MainActor
final class RoutePickerHost {
    let view: AVRoutePickerView = {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }()

    /// The picker opens its list from its own inner button; there is no other way to call it.
    func present() {
        view.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
    }
}

private struct RoutePicker: UIViewRepresentable {
    let host: RoutePickerHost

    func makeUIView(context: Context) -> AVRoutePickerView { host.view }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {}
}
