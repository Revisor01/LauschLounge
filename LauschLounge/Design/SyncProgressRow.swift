import SwiftUI
import LauschLoungeKit

/// A load in several steps: what is being fetched, a bar, and how far it got.
struct SyncProgressRow: View {
    let title: LocalizedStringKey
    let progress: SyncProgress?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer()
                if let progress, progress.total > 0 {
                    Text("\(progress.done) of \(progress.total)")
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(progress.done)))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            ProgressView(value: progress?.fraction ?? 0)
                .tint(Theme.accent)
                .animation(.easeOut(duration: 0.25), value: progress?.done)
        }
        .accessibilityElement(children: .combine)
    }
}
