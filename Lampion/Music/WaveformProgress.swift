import SwiftUI
import LampionKit

/// A scrubber drawn as a waveform: the played part in the accent color, the rest muted; drag or tap to seek.
struct WaveformProgress: View {
    private let samples: [Float]
    private let position: Double
    private let duration: Double
    private let onSeek: (Double) -> Void

    @State private var dragged: Double?

    /// - Parameter samples: bar heights from 0 to 1.
    init(samples: [Float], position: Double, duration: Double, onSeek: @escaping (Double) -> Void) {
        self.samples = samples
        self.position = position
        self.duration = duration
        self.onSeek = onSeek
    }

    private var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(max((dragged ?? position) / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                guard !samples.isEmpty else { return }
                let step = size.width / CGFloat(samples.count)
                let width = max(step * 0.62, 1)
                let playedX = size.width * fraction
                for (index, sample) in samples.enumerated() {
                    let height = max(CGFloat(sample) * size.height, 2)
                    let x = CGFloat(index) * step + (step - width) / 2
                    let bar = Path(roundedRect: CGRect(x: x, y: (size.height - height) / 2, width: width, height: height), cornerRadius: width / 2)
                    let played = x + width / 2 <= playedX
                    context.fill(bar, with: .color(played ? Theme.accent : Color.primary.opacity(0.22)))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0, proxy.size.width > 0 else { return }
                        dragged = min(max(value.location.x / proxy.size.width, 0), 1) * duration
                    }
                    .onEnded { _ in
                        if let dragged { onSeek(dragged) }
                        dragged = nil
                    }
            )
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Text(verbatim: "\(formatDuration(dragged ?? position)) / \(formatDuration(duration))"))
        .accessibilityAdjustableAction { direction in
            guard duration > 0 else { return }
            let step = max(duration / 20, 5)
            switch direction {
            case .increment: onSeek(min(position + step, duration))
            case .decrement: onSeek(max(position - step, 0))
            @unknown default: break
            }
        }
    }
}
