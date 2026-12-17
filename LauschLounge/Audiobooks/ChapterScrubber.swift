import SwiftUI
import LauschLoungeKit

/// A progress bar with a tick at each chapter start; drag scrubs freely, a tap near a tick lands on it.
struct ChapterScrubber: View {
    let position: Double
    let duration: Double
    /// Up to where the audio is already loaded, drawn lighter than what was heard.
    var loaded: Double?
    let chapters: [Chapter]
    @Binding var scrubbing: Double?
    let onSeek: (Double) -> Void

    @State private var dragged = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let shown = min(max((scrubbing ?? position) / duration, 0), 1)
            let height: CGFloat = scrubbing == nil ? 6 : 10
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.15))
                if let loaded, duration > 0 {
                    Capsule()
                        .fill(Theme.accent.opacity(0.3))
                        .frame(width: width * min(max(loaded / duration, 0), 1))
                        .animation(.easeOut(duration: 0.3), value: loaded)
                }
                Capsule().fill(Theme.accent).frame(width: width * shown)
                ForEach(chapters.markers(duration: duration), id: \.self) { marker in
                    Rectangle()
                        .fill(Color(.systemBackground).opacity(0.9))
                        .frame(width: 2)
                        .offset(x: width * marker - 1)
                }
            }
            .frame(height: height)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if abs(value.translation.width) > 4 { dragged = true }
                        scrubbing = min(max(value.location.x / width, 0), 1) * duration
                    }
                    .onEnded { value in
                        let raw = min(max(value.location.x / width, 0), 1) * duration
                        onSeek(dragged ? raw : chapters.snapped(raw, duration: duration, tolerance: 0.02))
                        dragged = false
                        scrubbing = nil
                    }
            )
            .animation(.easeOut(duration: 0.15), value: scrubbing == nil)
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(formatDuration(position))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSeek(min(duration, position + 30))
            case .decrement: onSeek(max(0, position - 15))
            @unknown default: break
            }
        }
    }
}
