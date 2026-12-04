import SwiftUI
import LampionKit

/// One moment in an item's life: added to the library, listened somewhere, heard to the end.
struct HistoryEvent: Identifiable {
    let date: Date
    let symbol: String
    let text: Text

    var id: String { "\(date.timeIntervalSince1970)-\(symbol)" }
}

/// An item's history, newest first; long ones open on demand.
struct ItemHistorySection: View {
    let events: [HistoryEvent]
    @State private var showsAll = false
    private let collapsed = 5

    var body: some View {
        let sorted = events.sorted { $0.date > $1.date }
        let total = String(sorted.count)
        if !sorted.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("History")
                    .font(.title3.weight(.semibold))
                VStack(spacing: 0) {
                    ForEach(Array((showsAll ? sorted : Array(sorted.prefix(collapsed))).enumerated()), id: \.element.id) { index, event in
                        if index > 0 { Divider().padding(.leading, 40) }
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: event.symbol)
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            event.text
                                .font(.subheadline)
                            Spacer(minLength: 8)
                            Text(event.date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 10)
                    }
                    if sorted.count > collapsed {
                        Divider()
                        Button {
                            withAnimation(.snappy) { showsAll.toggle() }
                        } label: {
                            Group {
                                if showsAll { Text("Show Less") } else { Text("Show All (\(total))") }
                            }
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.horizontal, 12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

extension HistoryEvent {
    static func added(_ date: Date?) -> [HistoryEvent] {
        date.map { [HistoryEvent(date: $0, symbol: "tray.and.arrow.down", text: Text("Added to the library"))] } ?? []
    }

    /// What this iPhone recorded: the first start, the last one and the last time heard to the end.
    static func onThisPhone(_ entry: ListeningHistory.Entry?) -> [HistoryEvent] {
        guard let entry else { return [] }
        var events = [HistoryEvent(date: entry.firstPlayed, symbol: "iphone", text: Text("First played on this iPhone"))]
        if entry.lastPlayed > entry.firstPlayed.addingTimeInterval(60) {
            events.append(HistoryEvent(date: entry.lastPlayed, symbol: "play.circle", text: Text("Played on this iPhone")))
        }
        if let finished = entry.lastFinished {
            events.append(HistoryEvent(date: finished, symbol: "checkmark.circle", text: Text("Heard to the end")))
        }
        return events
    }
}

/// Byte counts as the Files app shows them.
func formatBytes(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

/// Days as "4 Dec 2026".
func formatDay(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
