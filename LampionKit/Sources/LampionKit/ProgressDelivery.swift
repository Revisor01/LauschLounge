import Foundation

/// Regeln für Hörstände, die auf dem Gerät warten, bis der Server sie hat.
public enum ProgressDelivery {
    /// Ein Buch, das der Server nicht mehr kennt, nimmt er auch beim nächsten Versuch nicht an.
    public static func isRefused(_ error: Error) -> Bool {
        guard case MAError.server(let code, _) = error else { return false }
        return code == 404 || code == 410
    }
}
