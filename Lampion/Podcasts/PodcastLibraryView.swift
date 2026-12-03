import SwiftUI
import LampionKit

/// The podcast tab: subscribed shows, each opening its episodes.
struct PodcastLibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var podcasts: [MediaItem] = []
    @State private var loaded = false
    @State private var failed: String?
    @State private var search = ""

    private var shown: [MediaItem] {
        let needle = search.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return podcasts }
        return podcasts.filter { $0.name.localizedStandardContains(needle) || ($0.publisher ?? "").localizedStandardContains(needle) }
    }

    var body: some View {
        List(shown) { podcast in
            NavigationLink {
                PodcastDetailView(podcast: podcast)
            } label: {
                HStack(spacing: 12) {
                    ItemArtwork(item: podcast, size: 200, cornerRadius: 8)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(podcast.name)
                            .lineLimit(2)
                        if let publisher = podcast.publisher {
                            Text(publisher)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if podcasts.isEmpty {
                if let failed {
                    ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle", description: Text(failed))
                } else if !loaded {
                    ProgressView()
                } else {
                    ContentUnavailableView(
                        "No podcasts yet", systemImage: "mic",
                        description: Text("Add a podcast source in Music Assistant, then it shows up here.")
                    )
                }
            } else if shown.isEmpty {
                ContentUnavailableView.search(text: search)
            }
        }
        .navigationTitle("Podcasts")
        .searchable(text: $search, prompt: Text("Filter"))
        .task(id: model.client != nil) { if !loaded { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            podcasts = try await client.library(.podcasts, limit: 500)
            loaded = true
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
    }
}
