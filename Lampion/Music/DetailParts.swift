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
    /// A square button at the end, such as loading the whole album.
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            Button(action: play) {
                // A plain stack, because a list row drops the icon of a Label on a filled button.
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text("Play")
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button(action: shuffle) {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(shuffleDisabled)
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
    init(play: @escaping () -> Void, shuffle: @escaping () -> Void, radio: (() -> Void)? = nil, shuffleDisabled: Bool = false) {
        self.init(play: play, shuffle: shuffle, radio: radio, shuffleDisabled: shuffleDisabled) { EmptyView() }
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
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            TrackRow(item: track, numbered: numbered, showsArtist: showsArtist)
                .padding(.horizontal)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .contextMenu { MediaActions(item: track) }
        .overlay(alignment: .bottom) { Divider().padding(.leading, 54) }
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
