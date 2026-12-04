import SwiftUI

/// The look the listener picks in Settings: accent color and cover size; views follow a change at once.
@MainActor
@Observable
final class Appearance {
    static let shared = Appearance()

    enum Accent: String, CaseIterable, Identifiable {
        case lantern, blue, teal, green, red, pink, purple, indigo

        var id: String { rawValue }

        var color: Color {
            switch self {
            case .lantern: Color("AccentColor")
            case .blue: .blue
            case .teal: .teal
            case .green: .green
            case .red: .red
            case .pink: .pink
            case .purple: .purple
            case .indigo: .indigo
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
    var coverSize: CoverSize {
        didSet { UserDefaults.standard.set(coverSize.rawValue, forKey: "ui.coverSize") }
    }

    private init() {
        accent = UserDefaults.standard.string(forKey: "ui.accent").flatMap(Accent.init) ?? .lantern
        coverSize = UserDefaults.standard.string(forKey: "ui.coverSize").flatMap(CoverSize.init) ?? .medium
    }

    /// A cover width at the chosen size.
    func cover(_ base: CGFloat) -> CGFloat { (base * coverSize.scale).rounded() }
}
