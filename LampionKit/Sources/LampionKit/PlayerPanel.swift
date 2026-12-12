import Foundation

/// The player beside the library instead of the bar below it, where a wide screen leaves room.
public enum PlayerPanel {
    public static let width = 400.0
    public static let wantedKey = "ui.playerPanel"

    /// A landscape iPad; the largest phone held sideways and a narrow split view stay too small.
    public static func fits(width: Double, height: Double) -> Bool {
        width > height && width >= 1000
    }

    public static func shows(fits: Bool, wanted: Bool, playing: Bool) -> Bool {
        fits && wanted && playing
    }
}
