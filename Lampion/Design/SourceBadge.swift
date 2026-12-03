import SwiftUI
import LampionKit

extension MediaSource {
    /// A color per source family; letters carry the meaning, the color only helps the eye.
    var tint: Color {
        switch kind {
        case .plex: Color(red: 0.86, green: 0.58, blue: 0.04)
        case .spotify: Color(red: 0.11, green: 0.68, blue: 0.33)
        case .builtin: Theme.accent
        case .local: Color.secondary
        case .spokenWord: Color.brown
        case .other: Color.indigo
        }
    }
}

/// A monogram that marks a source, in place of a logo.
struct SourceBadge: View {
    @Environment(AppModel.self) private var model
    let source: MediaSource
    var size: CGFloat = 16
    /// Filled badges stay readable on top of artwork.
    var filled = false

    var body: some View {
        Group {
            if let symbol = source.symbolName {
                Image(systemName: symbol).font(.system(size: size * 0.56, weight: .semibold))
            } else {
                Text(verbatim: source.monogram).font(.system(size: size * 0.58, weight: .bold, design: .rounded))
            }
        }
        .foregroundStyle(filled ? Color.white : source.tint)
        .frame(minWidth: size, minHeight: size)
        .padding(.horizontal, source.monogram.count > 1 && source.symbolName == nil ? size * 0.16 : 0)
        .background(filled ? AnyShapeStyle(source.tint) : AnyShapeStyle(source.tint.opacity(0.16)), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
        .accessibilityLabel(Text(verbatim: model.music.name(of: source)))
    }
}

/// The badges of every source an item exists in.
struct SourceBadges: View {
    let item: MediaItem
    var size: CGFloat = 16
    var filled = false
    var limit = 3

    var body: some View {
        let sources = item.sources
        if !sources.isEmpty {
            HStack(spacing: 3) {
                ForEach(sources.prefix(limit)) { SourceBadge(source: $0, size: size, filled: filled) }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Names the sources of an item on its detail page.
struct AvailableOn: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let sources = item.sources
        if !sources.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Available on")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                HStack(spacing: 8) {
                    ForEach(sources) { source in
                        HStack(spacing: 6) {
                            SourceBadge(source: source, size: 18)
                            Text(verbatim: model.music.name(of: source)).font(.subheadline)
                        }
                        .padding(.vertical, 6)
                        .padding(.leading, 6)
                        .padding(.trailing, 10)
                        .background(.quaternary.opacity(0.5), in: Capsule())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
