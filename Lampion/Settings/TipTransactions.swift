import StoreKit

/// Finishes tips that complete outside the purchase sheet, such as an approved Ask to Buy.
enum TipTransactions {
    @MainActor private static var listener: Task<Void, Never>?

    @MainActor static func listen() {
        guard listener == nil else { return }
        listener = Task.detached {
            for await update in Transaction.updates {
                // Unverifizierte bleiben offen, damit StoreKit sie erneut zustellt.
                guard case .verified(let transaction) = update else { continue }
                await transaction.finish()
                await MainActor.run { ProfileSession.shared.model.answerSupport(.supported) }
            }
        }
    }
}
