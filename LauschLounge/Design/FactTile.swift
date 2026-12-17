import SwiftUI

/// A small fact: label above, value below; a link shows a chevron.
struct FactTile: View {
    let label: LocalizedStringKey
    let value: String
    var link = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Text(verbatim: value)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2, reservesSpace: true)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if link {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        // Every tile keeps room for two lines, so all are the same size.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Fact tiles in a grid as wide as the screen, so all of them show without scrolling.
struct FactRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8, alignment: .topLeading)], alignment: .leading, spacing: 8) {
            content
        }
    }
}

/// "Heard" with a check, for anything listened to the end.
struct HeardLabel: View {
    var count = 0

    var body: some View {
        Label {
            if count > 1 { Text("Heard \(String(count))×") } else { Text("Heard") }
        } icon: {
            Image(systemName: "checkmark.circle.fill")
        }
        .foregroundStyle(Theme.accent)
    }
}
