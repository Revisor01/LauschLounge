import SwiftUI
import LampionKit

/// A started book or episode: one tap on the button resumes, the cover opens the details.
struct ContinueCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// The show of an episode; nil for a book.
    var podcast: MediaItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NavigationLink {
                if let podcast {
                    EpisodeDetailView(episode: item, podcast: podcast)
                } else {
                    AudiobookDetailView(item: item)
                }
            } label: {
                ItemArtwork(item: item, size: 400, cornerRadius: 10, fallback: podcast, showsSource: false)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottomTrailing) {
                CoverPlayButton(isPlaying: model.isCurrent(item) && model.isPlaying, name: item.name) {
                    if model.isCurrent(item) { model.transport(.playPause) } else { model.play(item) }
                }
            }
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            // Every card keeps the same lines, so the covers in a row stay one size.
            Text(verbatim: podcast?.name ?? item.authors.joined(separator: ", "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1, reservesSpace: true)
            Group {
                if let left = model.remainingSeconds(of: item) {
                    Text("\(formatSpan(left)) left")
                } else {
                    Text(verbatim: " ")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .frame(width: Appearance.shared.cover(150))
        // Inside a list the menu would lift the whole shelf; the preview shows only this card.
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contextMenu {
            if let podcast {
                EpisodeMenu(episode: item, podcast: podcast)
            } else if item.provider == AudiobookshelfClient.provider || model.books.serves(item) {
                Button("Play", systemImage: "play") { model.play(item) }
                PlayedToggle(item: item, finishedWording: true)
                Button("Reset Progress", systemImage: "arrow.counterclockwise") {
                    Task { await model.books.discardProgress(item) }
                }
                Button("Remove from Continue Listening", systemImage: "minus.circle") {
                    Task { await model.books.hideFromContinueListening(item) }
                }
            }
        } preview: {
            ItemArtwork(item: item, size: 400, cornerRadius: 10, fallback: podcast, showsSource: false)
                .frame(width: 240, height: 240)
                .environment(model)
        }
    }
}
