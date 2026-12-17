import SwiftUI
import LauschLoungeKit

/// Opens the page that fits an item: album, artist, playlist, podcast, episode or book.
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        switch item.mediaType {
        case .podcastEpisode: EpisodeDetailView(episode: item, podcast: model.feeds.podcast(of: item))
        case .album: AlbumDetailView(item: item)
        case .artist: ArtistDetailView(item: item)
        case .playlist: PlaylistDetailView(item: item)
        case .podcast: PodcastDetailView(podcast: item)
        case .audiobook: AudiobookDetailView(item: item)
        default: ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle")
        }
    }
}

/// A track inside an album, a playlist or an artist's list.
struct TrackRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var numbered = false
    /// The artist line is left out where it would repeat the page's artist.
    var showsArtist = true
    /// Among the best-known tracks of its album.
    var popular = false

    private var isCurrent: Bool { model.isCurrent(item) }

    var body: some View {
        HStack(spacing: 12) {
            if numbered {
                Group {
                    if isCurrent {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: model.isPlaying)
                            .foregroundStyle(Theme.accent)
                    } else if let number = item.trackNumber, number > 0 {
                        Text("\(number)").foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline.monospacedDigit())
                .frame(width: 26, alignment: .trailing)
            } else {
                ItemArtwork(item: item, size: 120, cornerRadius: 4)
                    .frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                let line = [showsArtist ? item.subtitle : "", item.version ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if popular {
                Image(systemName: "flame.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Popular")
            }
            if let count = model.rating(of: item).map({ Int(($0 / 2).rounded()) }) {
                Label { Text(verbatim: "\(count)") } icon: { Image(systemName: "star.fill") }
                    .labelStyle(.titleAndIcon)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("\(count) stars"))
            }
            DownloadBadge(item: item)
            Text(formatDuration(item.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Menu {
                MediaActions(item: item)
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 32)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More")
        }
        .contentShape(Rectangle())
    }
}

