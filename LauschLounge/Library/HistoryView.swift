import SwiftUI
import LauschLoungeKit

/// Everything heard on this iPhone, by day: how often it was started and how often heard to the end.
struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsClear = false

    var body: some View {
        NavigationStack {
            let summary = model.listeningSummary
            List {
                if summary.total > 0 {
                    ListeningStatsSections(summary: summary)
                }
                ForEach(model.history.byDay(), id: \.day) { day in
                    Section {
                        ForEach(day.entries) { entry in
                            HistoryRow(entry: entry)
                                .swipeActions {
                                    Button("Remove", systemImage: "trash", role: .destructive) { model.removeFromHistory(entry.id) }
                                        .labelStyle(.iconOnly)
                                }
                        }
                    } header: {
                        Text(day.day, format: .dateTime.weekday(.wide).day().month(.wide))
                    }
                }
            }
            .overlay {
                if model.history.entries.isEmpty && summary.total == 0 {
                    ContentUnavailableView("Nothing heard yet", systemImage: "clock.arrow.circlepath", description: Text("What you listen to in Listen Lounge shows up here."))
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", role: .destructive) { confirmsClear = true }
                        .disabled(model.history.entries.isEmpty)
                        .confirmationDialog("Clear the whole history?", isPresented: $confirmsClear, titleVisibility: .visible) {
                            Button("Clear History", role: .destructive) { model.clearHistory() }
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// One heard item: cover, name, where it comes from, how often and when.
private struct HistoryRow: View {
    @Environment(AppModel.self) private var model
    let entry: ListeningHistory.Entry

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let page = ItemPage.of(entry.item)
        Button {
            guard let page else { return }
            // Opens where the item lives, as the player's album button does, instead of playing it.
            dismiss()
            model.openingPage = page
        } label: {
            HStack(spacing: 12) {
                ItemArtwork(item: entry.item, size: 120, cornerRadius: 6)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.item.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if !entry.item.subtitle.isEmpty {
                        Text(verbatim: entry.item.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    HistoryCounts(entry: entry)
                }
                Spacer(minLength: 0)
                // The beginning of the listening, not the last resume, which an app restart moves.
                Text(entry.began, format: .dateTime.hour().minute())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(page == nil)
        .contextMenu { MediaActions(item: entry.item) }
    }
}

/// "Started 3× · heard 2× · 1 h 20 min listened", shortened to what there is.
struct HistoryCounts: View {
    @Environment(AppModel.self) private var model
    let entry: ListeningHistory.Entry

    var body: some View {
        HStack(spacing: 10) {
            // The time comes first and stays whole; the count gives way if the line is short.
            if heard >= 30 {
                tight(Text("\(formatSpan(heard)) listened"), icon: Image(systemName: "clock"))
                    .fixedSize()
                    .layoutPriority(1)
            }
            if entry.finishes > 0 {
                tight(Text("Heard \(String(entry.finishes))×"), icon: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    /// A label's own gap between icon and text is too wide for a caption line.
    private func tight(_ text: Text, icon: some View) -> some View {
        HStack(spacing: 3) {
            icon
            text
        }
    }

    /// The part heard of a listening still under way counts too.
    private var heard: Double {
        let duration = entry.item.duration ?? 0
        let left = model.remainingSeconds(of: entry.item) ?? duration
        let inProgress = left > 0 && left < duration ? duration - left : 0
        return entry.heardSeconds(inProgress: inProgress)
    }
}
