import SwiftUI
import LampionKit

/// The scrolling page behind an album, artist or playlist, lit in the cover's color.
struct DetailPage<Content: View>: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let glow: Color
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) { content }
                .padding(.bottom, 24)
        }
        .background { LanternGlow(color: glow) }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    MediaActions(item: item)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
    }
}

/// Play, shuffle and radio under a detail header.
struct PlayButtons<Accessory: View>: View {
    var play: () -> Void
    var shuffle: () -> Void
    var radio: (() -> Void)?
    var shuffleDisabled = false
    /// The whole length, shown under the word as on audiobooks.
    var duration: Double?
    /// A square button at the end, such as loading the whole album.
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            Button(action: play) {
                // A plain stack, because a list row drops the icon of a Label on a filled button.
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Play")
                            .font(.headline)
                        if let duration, duration > 0 {
                            Text(verbatim: formatSpan(duration))
                                .font(.caption.weight(.medium))
                                .opacity(0.85)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button(action: shuffle) {
                SideButton { Image(systemName: "shuffle").foregroundStyle(Theme.accent) }
            }
            .buttonStyle(.plain)
            .disabled(shuffleDisabled)
            .opacity(shuffleDisabled ? 0.4 : 1)
            .accessibilityLabel("Shuffle")
            if let radio {
                Button(action: radio) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Start Radio")
            }
            accessory
        }
        .controlSize(.large)
    }
}

extension PlayButtons where Accessory == EmptyView {
    init(play: @escaping () -> Void, shuffle: @escaping () -> Void, radio: (() -> Void)? = nil, shuffleDisabled: Bool = false, duration: Double? = nil) {
        self.init(play: play, shuffle: shuffle, radio: radio, shuffleDisabled: shuffleDisabled, duration: duration) { EmptyView() }
    }
}

/// A heading inside a detail page.
struct DetailSectionTitle: View {
    let title: LocalizedStringKey
    var body: some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.top, 24)
            .padding(.bottom, 8)
    }
}

/// A tappable track line with a hairline below, for pages built without a List.
struct TrackLine: View {
    let track: MediaItem
    var numbered = false
    var showsArtist = true
    var popular = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            TrackRow(item: track, numbered: numbered, showsArtist: showsArtist, popular: popular)
                .padding(.horizontal)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .contextMenu { MediaActions(item: track) }
        .overlay(alignment: .bottom) { Divider().padding(.leading, 54) }
    }
}

/// An album as a line among tracks, with its source on the cover.
struct AlbumLine: View {
    let album: MediaItem

    var body: some View {
        NavigationLink(value: album) {
            HStack(spacing: 12) {
                ItemArtwork(item: album, size: 120, cornerRadius: 4)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.name).lineLimit(1)
                    Group {
                        if let year = album.year, year > 0 {
                            Text("Album · \(String(year))")
                        } else {
                            Text("Album")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { MediaActions(item: album) }
        .overlay(alignment: .bottom) { Divider().padding(.leading, 70) }
    }
}

/// Loading and failure inside a detail page.
struct DetailState: View {
    let loading: Bool
    let failed: String?
    let isEmpty: Bool

    var body: some View {
        if isEmpty {
            if loading {
                ProgressView().padding(.top, 40)
            } else if let failed {
                ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
            }
        }
    }
}

/// Sums track lengths for a footer line.
func totalDuration(_ tracks: [MediaItem]) -> String {
    let seconds = tracks.compactMap(\.duration).reduce(0, +)
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
    formatter.unitsStyle = .short
    return formatter.string(from: seconds) ?? ""
}
