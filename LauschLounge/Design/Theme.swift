import SwiftUI

/// Lausch Lounge's own look in a 60-30-10 split: the system background carries most, surfaces hold content, the accent marks what acts or is active.
enum Theme {
    /// The accent picked in Settings, the bordeaux of the icon unless changed; kept for play, progress and active states.
    @MainActor static var accent: Color { Appearance.shared.accentColor }

    /// The accent as a filled surface under white text and symbols.
    @MainActor static var fill: Color { Appearance.shared.fillColor }

    /// Cards, tiles and grouped content on top of the background.
    static let surface = Color(.secondarySystemBackground)

    /// Glow behind the player when the artwork gives no color, in the wine of the icon.
    static let glow = Color(red: 0.62, green: 0.2, blue: 0.38)
}

/// The glow of a paper lantern behind content: a soft radial light in the artwork's color.
struct LanternGlow: View {
    var color: Color
    /// Fills the whole screen with the color, fading downwards, instead of a glow at the top.
    var fills = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(.systemBackground)
                if fills {
                    LinearGradient(colors: [color.opacity(0.8), color.opacity(0.45), color.opacity(0.2)], startPoint: .top, endPoint: .bottom)
                } else {
                    RadialGradient(
                        colors: [color.opacity(0.55), color.opacity(0.18), .clear],
                        center: UnitPoint(x: 0.5, y: 0.28),
                        startRadius: 0,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.75
                    )
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: color)
    }
}

extension Color {
    /// The same hue with less light; mix(with:) needs iOS 18.
    func darkened(by share: Double) -> Color {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(self).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return Color(hue: hue, saturation: saturation, brightness: brightness * (1 - share), opacity: alpha)
    }
}

/// A small dot that marks where an item comes from, without naming the provider.
struct SourceDot: View {
    let provider: String

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .accessibilityLabel(Text(verbatim: provider))
    }

    private var color: Color {
        let domain = provider.split(separator: "-").first.map(String.init) ?? provider
        switch domain {
        case "library", "filesystem_local", "filesystem_smb": return .secondary
        case "plex": return .orange
        case "subsonic": return .blue
        case "jellyfin": return .purple
        case "audiobookshelf": return .brown
        case "tunein", "radiobrowser", "ard_audiothek": return .teal
        default: return .gray
        }
    }
}

/// Formats seconds as m:ss or h:mm:ss.
func formatDuration(_ seconds: Double?) -> String {
    guard let seconds, seconds.isFinite, seconds >= 0 else { return "–:––" }
    let total = Int(seconds.rounded(.down))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
    return String(format: "%d:%02d", minutes, secs)
}

extension View {
    /// Widens the tap area of a small control of the given drawn size to 44 pt, without moving anything on screen.
    func tapArea(width: CGFloat, height: CGFloat) -> some View {
        frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            // Negativer Rand gibt den Zuwachs im Layout zurück, die Tippfläche bleibt.
            .padding(.horizontal, -max(0, 44 - width) / 2)
            .padding(.vertical, -max(0, 44 - height) / 2)
    }
}
