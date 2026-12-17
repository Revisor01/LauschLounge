import SwiftUI
import LauschLoungeKit

/// A started book or episode: one tap on the button resumes, the cover opens the details.
struct ContinueCard: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// The show of an episode; nil for a book.
    var podcast: MediaItem?
    /// Hosted apart from the navigation stack, where a link would not push; the tab opens the page instead.
    var opensThroughTab = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            cover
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
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contextMenu { if !opensThroughTab { cardMenu } }
    }

    @ViewBuilder
    private var cardMenu: some View {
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
    }

    @ViewBuilder
    private var cover: some View {
        let artwork = ItemArtwork(item: item, size: 400, cornerRadius: 10, fallback: podcast, showsSource: false)
        if opensThroughTab {
            // Hosted inside a list row, the card's context menu never opened; a menu button opens on a long press of its own.
            Menu {
                cardMenu
            } label: {
                artwork
            } primaryAction: {
                model.openingPage = item
            }
            .menuIndicator(.hidden)
        } else {
            NavigationLink {
                if let podcast {
                    EpisodeDetailView(episode: item, podcast: podcast)
                } else {
                    AudiobookDetailView(item: item)
                }
            } label: { artwork }
        }
    }
}

/// Hosts a shelf apart from the list around it: inside a list row a long press lifts the whole row, not the touched card.
struct OutsideTheList<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content)
        host.sizingOptions = .intrinsicContentSize
        host.view.backgroundColor = .clear
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Content>, context: Context) {
        host.rootView = content
    }

    /// The list row asks for a height; without this answer the hosted shelf got none and stayed empty.
    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController host: UIHostingController<Content>, context: Context) -> CGSize? {
        let width = proposal.width ?? UIScreen.main.bounds.width
        let fitted = host.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: fitted.height)
    }
}
