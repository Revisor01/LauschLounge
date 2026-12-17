import Foundation

/// Regeln für Hörstände, die auf dem Gerät warten, bis der Server sie hat.
public enum ProgressDelivery {
    /// Ein Buch, das der Server nicht mehr kennt, nimmt er auch beim nächsten Versuch nicht an.
    public static func isRefused(_ error: Error) -> Bool {
        guard case MAError.server(let code, _) = error else { return false }
        return code == 404 || code == 410
    }

    /// So lange gilt ein Hörstand als eben gehört und geht ohne Rückfrage hinaus.
    public static let fresh: TimeInterval = 120

    /// Nur ein Hörstand, der gewartet hat, kann vom Server überholt sein; jede Meldung zu prüfen, verdoppelte die Anfragen.
    public static func needsCheck(heardAt: Date?, now: Date) -> Bool {
        guard let heardAt else { return false }
        return now.timeIntervalSince(heardAt) > fresh
    }

    /// Was der Server nach dem Hören hier von einem anderen Gerät bekam, bleibt stehen.
    public static func isOutdated(heardAt: Date?, serverUpdated: Date?) -> Bool {
        guard let heardAt, let serverUpdated else { return false }
        return serverUpdated > heardAt
    }
}
