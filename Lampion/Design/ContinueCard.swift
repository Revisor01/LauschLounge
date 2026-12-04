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
                Button {
                    if model.isCurrent(item) { model.transport(.playPause) } else { model.play(item) }
                } label: {
                    Image(systemName: model.isCurrent(item) && model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Theme.accent, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
                .padding(8)
                .accessibilityLabel(Text("Resume \(item.name)"))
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
    }
}
