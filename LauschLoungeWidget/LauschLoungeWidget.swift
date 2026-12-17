import SwiftUI
import WidgetKit
import CoreImage
import AppIntents
import LauschLoungeKit

/// Widgets and controls of Lausch Lounge.
@main
struct LauschLoungeWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        if #available(iOS 18, *) {
            PlayPauseControl()
        }
    }
}

/// One moment of the widget.
struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: NowPlayingSnapshot?
    let signedIn: Bool
}

/// Reads the shared state and refreshes it from the server when possible.
struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, snapshot: .preview, signedIn: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(NowPlayingEntry(date: .now, snapshot: context.isPreview ? .preview : NowPlayingSnapshot.load(), signedIn: true))
    }

    /// The app writes what plays whenever it changes; the widget only reads it.
    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let snapshot = NowPlayingSnapshot.load()
        let entry = NowPlayingEntry(date: .now, snapshot: snapshot, signedIn: true)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// The current item with play and pause.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nowPlaying, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("Shows what plays in Listen Lounge and lets you pause or skip.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: NowPlayingEntry

    /// White on the cover's colour; the system's own colour where it tints or blurs the widget.
    private var ink: Color { renderingMode == .fullColor ? .white : .primary }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, entry.signedIn, snapshot.title != nil {
                switch family {
                case .systemMedium: medium(snapshot)
                case .accessoryRectangular: rectangular(snapshot)
                default: small(snapshot)
                }
            } else {
                idle
            }
        }
        .foregroundStyle(ink)
        .containerBackground(for: .widget) {
            WidgetBackground(tint: entry.snapshot?.artwork.flatMap(CoverTint.color(of:)))
        }
        .widgetURL(URL(string: "lampion://now-playing"))
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "light.cylindrical.ceiling.fill")
                .font(.title2)
                .widgetAccentable()
            Spacer(minLength: 0)
            Text("Nothing is playing")
                .font(.headline)
            Text("Play something in Listen Lounge.")
                .font(.caption)
                .opacity(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func small(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Artwork(data: snapshot.artwork)
                    .frame(width: 64, height: 64)
                Spacer(minLength: 8)
                PlayPauseButton(isPlaying: snapshot.state == .playing, size: 38)
            }
            Spacer(minLength: 6)
            titles(snapshot, title: .subheadline)
            ProgressBar(snapshot: snapshot)
                .padding(.top, 8)
        }
    }

    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 16) {
            Artwork(data: snapshot.artwork)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 0) {
                titles(snapshot, title: .headline)
                Spacer(minLength: 6)
                ProgressBar(snapshot: snapshot)
                HStack(spacing: 0) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityLabel(Text("Previous"))
                    PlayPauseButton(isPlaying: snapshot.state == .playing, size: 42)
                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .accessibilityLabel(Text("Next"))
                }
                .buttonStyle(.plain)
                .font(.title3)
                .padding(.top, 8)
            }
        }
    }

    private func titles(_ snapshot: NowPlayingSnapshot, title font: Font) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(snapshot.title ?? "")
                .font(font.weight(.semibold))
                .lineLimit(2)
            if let subtitle = snapshot.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .opacity(0.75)
                    .lineLimit(1)
            }
        }
    }

    private func rectangular(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.title ?? "")
                    .font(.headline)
                    .lineLimit(1)
                if let subtitle = snapshot.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .lineLimit(1)
                }
                ProgressBar(snapshot: snapshot)
            }
            Button(intent: PlayPauseIntent()) {
                Image(systemName: snapshot.state == .playing ? "pause.fill" : "play.fill")
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(snapshot.state == .playing ? Text("Pause") : Text("Play"))
        }
    }
}

/// A thin bar that runs on by itself while playing, so the widget needs no refresh for it.
private struct ProgressBar: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let snapshot: NowPlayingSnapshot

    var body: some View {
        if let duration = snapshot.duration, duration > 0 {
            Group {
                if snapshot.state == .playing, snapshot.elapsed < duration {
                    let start = snapshot.startedAt
                    ProgressView(timerInterval: start...start.addingTimeInterval(duration), countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                } else {
                    ProgressView(value: min(snapshot.elapsed, duration), total: duration)
                }
            }
            .progressViewStyle(.linear)
            .tint(renderingMode == .fullColor ? .white : .primary)
            .labelsHidden()
        }
    }
}

private struct PlayPauseButton: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let isPlaying: Bool
    var size: CGFloat = 40

    var body: some View {
        Button(intent: PlayPauseIntent()) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(renderingMode == .fullColor ? Color.black.opacity(0.85) : .primary)
                .frame(width: size, height: size)
                .background(renderingMode == .fullColor ? AnyShapeStyle(.white) : AnyShapeStyle(.fill.tertiary), in: Circle())
                .widgetAccentable()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
    }
}

private struct Artwork: View {
    let data: Data?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                coverImage(image)
                    .scaledToFill()
            } else {
                Rectangle().fill(.white.opacity(0.15))
                    .overlay { Image(systemName: "music.note").font(.title2).opacity(0.7) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
    }

    /// Keeps the cover in colour on an accented Home Screen, where iOS 18 offers that.
    @ViewBuilder
    private func coverImage(_ image: UIImage) -> some View {
        if #available(iOS 18, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor)
        } else {
            Image(uiImage: image).resizable()
        }
    }
}

/// The cover's colour, darkened so white text stays readable on it.
enum CoverTint {
    static func color(of data: Data) -> Color? {
        guard let image = CIImage(data: data) else { return nil }
        let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: image.extent)])
        guard let output = filter?.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(
            output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil
        )
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(hue: hue, saturation: min(saturation * 1.1, 0.85), brightness: min(max(brightness, 0.25), 0.5))
    }
}

private struct WidgetBackground: View {
    let tint: Color?

    var body: some View {
        let base = tint ?? Color("AccentColor")
        if #available(iOS 18, *) {
            LinearGradient(colors: [base, base.mix(with: .black, by: 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            LinearGradient(colors: [base, base], startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

/// Play and pause from Control Center and the Lock Screen.
@available(iOS 18, *)
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playPauseControl, provider: PlayPauseValueProvider()) { isPlaying in
            ControlWidgetToggle("Listen Lounge", isOn: isPlaying, action: SetPlayingIntent()) { on in
                Label(on ? LocalizedStringKey("Playing") : LocalizedStringKey("Paused"), systemImage: on ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play or Pause")
        .description("Plays or pauses the speaker last chosen in Listen Lounge.")
    }
}

@available(iOS 18, *)
struct PlayPauseValueProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        NowPlayingSnapshot.load()?.state == .playing
    }
}

extension NowPlayingSnapshot {
    static let preview = NowPlayingSnapshot(
        playerId: "preview", queueId: "preview", playerName: "Wohnzimmer",
        title: "Clair de Lune", subtitle: "Claude Debussy", state: .playing
    )
}
