import SwiftUI

/// The look the listener picks in Settings: accent color and cover size; views follow a change at once.
@MainActor
@Observable
final class Appearance {
    static let shared = Appearance()

    enum Accent: String, CaseIterable, Identifiable {
        case lantern, blue, teal, green, red, pink, purple, indigo, custom

        var id: String { rawValue }

        @MainActor var color: Color {
            switch self {
            case .lantern: Color("AccentColor")
            case .blue: .blue
            case .teal: .teal
            case .green: .green
            case .red: .red
            case .pink: .pink
            case .purple: .purple
            case .indigo: .indigo
            case .custom: Appearance.shared.customColor
            }
        }

        var name: LocalizedStringKey {
            switch self {
            case .lantern: "Lantern"
            case .blue: "Blue"
            case .teal: "Teal"
            case .green: "Green"
            case .red: "Red"
            case .pink: "Pink"
            case .purple: "Purple"
            case .indigo: "Indigo"
            case .custom: "Own Color"
            }
        }
    }

    enum CoverSize: String, CaseIterable, Identifiable {
        case small, medium, large

        var id: String { rawValue }

        var scale: CGFloat {
            switch self {
            case .small: 0.78
            case .medium: 1
            case .large: 1.3
            }
        }

        var name: LocalizedStringKey {
            switch self {
            case .small: "Small"
            case .medium: "Medium"
            case .large: "Large"
            }
        }
    }

    var accent: Accent {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: "ui.accent") }
    }
    /// The color chosen freely; used while the accent is set to it.
    var customColor: Color {
        didSet {
            let rgba = Self.components(of: customColor)
            UserDefaults.standard.set(rgba, forKey: "ui.accent.custom")
        }
    }
    var coverSize: CoverSize {
        didSet { UserDefaults.standard.set(coverSize.rawValue, forKey: "ui.coverSize") }
    }
    /// Time and battery at the top stay away, for an iPad in a frame on the wall.
    /// The whole player takes the cover's color, not only the glow behind the artwork.
    var coverColoredPlayer: Bool {
        didSet { UserDefaults.standard.set(coverColoredPlayer, forKey: "ui.coverColoredPlayer") }
    }
    var hidesStatusBar: Bool {
        didSet { UserDefaults.standard.set(hidesStatusBar, forKey: "ui.hidesStatusBar") }
    }

    private init() {
        accent = UserDefaults.standard.string(forKey: "ui.accent").flatMap(Accent.init) ?? .lantern
        let rgba = UserDefaults.standard.array(forKey: "ui.accent.custom") as? [Double] ?? []
        customColor = rgba.count == 4 ? Color(.sRGB, red: rgba[0], green: rgba[1], blue: rgba[2], opacity: rgba[3]) : Color("AccentColor")
        coverSize = UserDefaults.standard.string(forKey: "ui.coverSize").flatMap(CoverSize.init) ?? .medium
        hidesStatusBar = UserDefaults.standard.bool(forKey: "ui.hidesStatusBar")
        coverColoredPlayer = UserDefaults.standard.bool(forKey: "ui.coverColoredPlayer")
    }

    var accentColor: Color { accent.color }

    private static func components(of color: Color) -> [Double] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a].map { Double($0) }
    }

    /// A cover width at the chosen size.
    func cover(_ base: CGFloat) -> CGFloat { (base * coverSize.scale).rounded() }
}
