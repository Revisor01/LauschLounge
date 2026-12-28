import Foundation

/// Ob ein Stream, der keine Daten mehr hat, an seinem Ende steht.
public enum StreamEnd {
    /// So lange muss der Stream still stehen, bevor er als zu Ende gilt; ein kurzer Netzaussetzer erholt sich vorher.
    public static let patience: Duration = .seconds(10)

    /// Manche Dateien sind kürzer als ihre angegebene Länge; der Player wartet dann am Ende, statt es zu melden.
    public static func isNear(position: Double, start: Double, end: Double?) -> Bool {
        guard let end, end > start, position >= start else { return false }
        let slack = max(30, (end - start) * 0.02)
        return position >= end - slack
    }
}
