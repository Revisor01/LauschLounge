import SwiftUI

/// Title and subtitle under a cover: the subtitle follows the title directly, the room for a second title line stays below both.
struct CellCaption: View {
    let title: Text
    let subtitle: Text
    var alignment: HorizontalAlignment = .leading

    private var textAlignment: TextAlignment { alignment == .center ? .center : .leading }

    var body: some View {
        ZStack(alignment: Alignment(horizontal: alignment, vertical: .top)) {
            // Keeps every cell in a row as tall as one with a two-line title, so the covers stay one size.
            VStack(spacing: 2) {
                Text(verbatim: " ").font(.subheadline.weight(.medium)).lineLimit(2, reservesSpace: true)
                Text(verbatim: " ").font(.caption)
            }
            .hidden()
            .accessibilityHidden(true)
            VStack(alignment: alignment, spacing: 2) {
                title
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(textAlignment)
                subtitle
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
    }
}
