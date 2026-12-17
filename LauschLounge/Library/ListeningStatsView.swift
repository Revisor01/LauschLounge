import SwiftUI
import Charts
import LauschLoungeKit

/// The figures above the history, as list sections of their own: today, the totals and where the time went.
struct ListeningStatsSections: View {
    let summary: ListeningSummary

    var body: some View {
        Section {
            TodayCard(summary: summary)
        } header: {
            Text("Today")
        }
        Section {
            totals
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        } header: {
            Text("Overview")
        }
        let parts = shares
        if !parts.isEmpty {
            Section {
                ShareBar(parts: parts)
                    .padding(.vertical, 6)
                ForEach(parts) { ShareRow(part: $0) }
            } header: {
                Text("Where the Time Went")
            }
        }
    }

    private var totals: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(symbol: "calendar", label: "Last 7 Days", value: formatListened(summary.week))
            StatTile(symbol: "infinity", label: "All Time", value: formatListened(summary.total))
            if let weekday = summary.favoriteWeekday {
                StatTile(symbol: "heart", label: "Favorite Day", value: Calendar.current.weekdaySymbols[weekday - 1])
            }
            if let longest = summary.longestDay {
                let day = longest.day.formatted(.dateTime.day().month(.abbreviated).year())
                StatTile(symbol: "trophy", label: "Longest Day", value: formatListened(longest.seconds), detail: day)
            }
        }
    }

    /// Largest first, the accent fading from part to part.
    private var shares: [Share] {
        let kinds = summary.byKind
        var parts = [
            Share(id: "music", title: "Music", symbol: "music.note", seconds: kinds[.music] ?? 0),
            Share(id: "audiobook", title: "Audiobooks", symbol: "book", seconds: kinds[.audiobook] ?? 0),
            Share(id: "podcast", title: "Podcasts", symbol: "mic", seconds: kinds[.podcast] ?? 0),
            Share(id: "radio", title: "Radio", symbol: "dot.radiowaves.left.and.right", seconds: kinds[.radio] ?? 0),
            Share(id: "elsewhere", title: "Other Players", symbol: "hifispeaker.2", seconds: summary.elsewhere),
        ]
        .filter { $0.seconds >= 60 }
        .sorted { $0.seconds > $1.seconds }
        let total = max(1, parts.reduce(0) { $0 + $1.seconds })
        let shades = [1.0, 0.7, 0.48, 0.32, 0.2]
        for index in parts.indices {
            parts[index].share = parts[index].seconds / total
            parts[index].shade = shades[min(index, shades.count - 1)]
        }
        return parts
    }
}

private struct Share: Identifiable {
    let id: String
    let title: LocalizedStringKey
    let symbol: String
    let seconds: Double
    var share = 0.0
    var shade = 1.0
}

/// Today in large, the streak beside it and the last seven days below.
private struct TodayCard: View {
    let summary: ListeningSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text(verbatim: formatListened(summary.today))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if summary.streak > 1 {
                    StreakBadge(days: summary.streak)
                }
            }
            WeekChart(days: summary.lastWeek)
                .frame(height: 96)
        }
        .padding(.vertical, 8)
    }
}

/// Each kind's share of all the time as one bar.
private struct ShareBar: View {
    let parts: [Share]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(parts) { part in
                    Rectangle()
                        .fill(Theme.accent.opacity(part.shade))
                        .frame(width: max(3, (proxy.size.width - CGFloat(parts.count - 1) * 2) * part.share))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// One kind: its color, name, time and share, all on one line.
private struct ShareRow: View {
    let part: Share

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.accent.opacity(part.shade))
                .frame(width: 10, height: 10)
            Image(systemName: part.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(part.title)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(verbatim: formatListened(part.seconds))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(1)
            Text(verbatim: percent)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    /// A sliver shows as "<1 %" rather than a misleading zero.
    private var percent: String {
        if part.share > 0, part.share < 0.005 { return "<" + 0.01.formatted(.percent.precision(.fractionLength(0))) }
        return part.share.formatted(.percent.precision(.fractionLength(0)))
    }
}

/// Seven bars, today's in the accent.
private struct WeekChart: View {
    let days: [ListeningSummary.Day]

    var body: some View {
        let today = days.last?.day
        Chart(days, id: \.day) { day in
            BarMark(
                x: .value("Day", day.day, unit: .day),
                y: .value("Minutes", day.seconds / 60)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(day.day == today ? Theme.accent : Color.secondary.opacity(0.3))
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day)) { _ in
                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Last 7 Days"))
        .accessibilityValue(Text(verbatim: days.map { "\($0.day.formatted(.dateTime.weekday(.wide))) \(formatListened($0.seconds))" }.joined(separator: ", ")))
    }
}

/// "5 days in a row" with a flame.
private struct StreakBadge: View {
    let days: Int

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "flame.fill")
                .font(.title3)
                .foregroundStyle(Theme.accent)
            Text(verbatim: "\(days)")
                .font(.system(.title3, design: .rounded).weight(.bold))
            Text("Days in a Row")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// A figure with a symbol, a label and, if given, a small line below, on its own card.
private struct StatTile: View {
    let symbol: String
    let label: LocalizedStringKey
    let value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(verbatim: value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(verbatim: detail ?? " ")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // Same card as the list rows, so the tiles stand apart from the grey behind them.
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// Hours and minutes, down to "0 min".
func formatListened(_ seconds: Double) -> String {
    let minutes = Int((max(0, seconds) / 60).rounded(.down))
    let units: Set<Duration.UnitsFormatStyle.Unit> = minutes < 60 ? [.minutes] : [.hours, .minutes]
    return Duration.seconds(minutes * 60).formatted(.units(allowed: units, width: .abbreviated))
}
