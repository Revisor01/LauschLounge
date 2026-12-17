import SwiftUI
import LauschLoungeKit

/// A scrubber drawn as a waveform: the played part fills bar by bar in the accent color, a playhead marks the spot,
/// and while dragging the bars grow and a bubble names the time under the finger.
struct WaveformProgress: View {
    private let samples: [Float]
    private let position: Double
    private let duration: Double
    private let loaded: Double?
    @Binding private var scrubbing: Double?
    private let onSeek: (Double) -> Void

    /// - Parameter samples: bar heights from 0 to 1.
    init(samples: [Float], position: Double, duration: Double, loaded: Double? = nil, scrubbing: Binding<Double?>, onSeek: @escaping (Double) -> Void) {
        self.samples = samples
        self.position = position
        self.duration = duration
        self.loaded = loaded
        _scrubbing = scrubbing
        self.onSeek = onSeek
    }

    private var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(max((scrubbing ?? position) / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    draw(in: &context, size: size)
                }
                .scaleEffect(y: scrubbing == nil ? 1 : 1.25, anchor: .center)
                .animation(.spring(duration: 0.25), value: scrubbing == nil)
                if let scrubbing {
                    bubble(scrubbing, width: size.width)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0, size.width > 0 else { return }
                        scrubbing = min(max(value.location.x / size.width, 0), 1) * duration
                    }
                    .onEnded { _ in
                        if let scrubbing { onSeek(scrubbing) }
                        scrubbing = nil
                    }
            )
            .sensoryFeedback(.selection, trigger: scrubbing == nil)
        }
        .frame(height: 56)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(Text(verbatim: "\(formatDuration(scrubbing ?? position)) / \(formatDuration(duration))"))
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

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard !samples.isEmpty, size.width > 0 else { return }
        let step = size.width / CGFloat(samples.count)
        let barWidth = max(step * 0.6, 1)
        let middle = size.height / 2
        var bars = Path()
        for (index, sample) in samples.enumerated() {
            let height = max(CGFloat(sample) * size.height * 0.9, 3)
            let x = CGFloat(index) * step + (step - barWidth) / 2
            bars.addRoundedRect(in: CGRect(x: x, y: middle - height / 2, width: barWidth, height: height), cornerSize: CGSize(width: barWidth / 2, height: barWidth / 2))
        }
        let playedX = size.width * fraction
        context.fill(bars, with: .color(Color.primary.opacity(0.18)))
        if let loaded, duration > 0 {
            var ready = context
            ready.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * min(max(loaded / duration, 0), 1), height: size.height)))
            ready.fill(bars, with: .color(Theme.accent.opacity(0.3)))
        }
        // The played part is cut at the exact spot, so the fill moves smoothly inside a bar instead of jumping bar by bar.
        var played = context
        played.clip(to: Path(CGRect(x: 0, y: 0, width: playedX, height: size.height)))
        played.fill(bars, with: .linearGradient(
            Gradient(colors: [Theme.accent.opacity(0.75), Theme.accent]),
            startPoint: .zero, endPoint: CGPoint(x: max(playedX, 1), y: 0)
        ))
        let head = Path(roundedRect: CGRect(x: playedX - 1, y: 0, width: 2, height: size.height), cornerRadius: 1)
        context.fill(head, with: .color(Theme.accent))
        let knob = scrubbing == nil ? 6.0 : 9.0
        context.fill(Path(ellipseIn: CGRect(x: playedX - knob, y: middle - knob, width: knob * 2, height: knob * 2)), with: .color(Theme.accent))
    }

    private func bubble(_ seconds: Double, width: CGFloat) -> some View {
        let x = width * fraction
        return Text(formatDuration(seconds))
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.fill, in: Capsule())
            .fixedSize()
            .alignmentGuide(.leading) { $0.width / 2 - min(max(x, $0.width / 2), width - $0.width / 2) }
            .offset(y: -30)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}
