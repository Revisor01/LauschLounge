import SwiftUI
import LauschLoungeKit

/// A job that keeps running while the screens are in use.
struct BackgroundWork: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let symbol: String
    /// From 0 to 1; nil when the job cannot say.
    let progress: Double?
    let done: Int?
    let total: Int?
}

/// A small ring at the top left while something loads in the background; a tap says what.
struct BackgroundActivityButton: View {
    @Environment(AppModel.self) private var model
    @State private var showsDetails = false

    var body: some View {
        let work = model.backgroundWork
        if !work.isEmpty {
            Button { showsDetails = true } label: {
                ring(work)
            }
            .accessibilityLabel(Text("Loading in the Background"))
            .popover(isPresented: $showsDetails) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(work) { WorkRow(work: $0) }
                }
                .padding()
                .frame(minWidth: 280)
                .presentationCompactAdaptation(.popover)
            }
        }
    }

    @ViewBuilder
    private func ring(_ work: [BackgroundWork]) -> some View {
        let known = work.compactMap(\.progress)
        if known.count == work.count, !known.isEmpty {
            ZStack {
                Circle().stroke(.secondary.opacity(0.3), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: max(0.03, known.reduce(0, +) / Double(known.count)))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: known.reduce(0, +))
            }
            .frame(width: 20, height: 20)
        } else {
            ProgressView()
        }
    }
}

private struct WorkRow: View {
    let work: BackgroundWork

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(work.title, systemImage: work.symbol)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 12)
                if let done = work.done, let total = work.total, total > 0 {
                    Text("\(done) of \(total)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if let total = work.total {
                    Text(verbatim: "\(total)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let progress = work.progress {
                ProgressView(value: progress).tint(Theme.accent)
            } else {
                ProgressView(value: nil as Double?).progressViewStyle(.linear).tint(Theme.accent)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
