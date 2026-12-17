import SwiftUI
import LauschLoungeKit

/// How many books were finished lately and how long they ran, over a chosen span of days.
struct FinishedBooksCard: View {
    @Environment(AppModel.self) private var model
    @AppStorage("audiobooks.finishedDays", store: ActiveProfile.defaults) private var days = 365

    static let dayChoices = [7, 30, 365]

    var body: some View {
        let since = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let finished = model.history.finishedBooks(since: since)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Finished Books")
                    .font(.title3.weight(.semibold))
                Spacer()
                Menu {
                    Picker("Span", selection: $days) {
                        ForEach(Self.dayChoices, id: \.self) { Text("\($0) days").tag($0) }
                    }
                } label: {
                    Text("\(days) days")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.2), in: Capsule())
                }
            }
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(finished.count)")
                        .font(.largeTitle.weight(.bold).monospacedDigit())
                    if finished.seconds > 0 {
                        Text(formatSpan(finished.seconds))
                            .font(.subheadline)
                            .opacity(0.85)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fill.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .padding(.horizontal)
    }
}
