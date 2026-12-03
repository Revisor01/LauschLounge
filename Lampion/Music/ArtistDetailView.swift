import SwiftUI
import LampionKit

/// An artist: top tracks, the albums in the library, and what each streaming source has beyond that.
struct ArtistDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var full: MediaItem?
    @State private var topTracks: [MediaItem] = []
    @State private var libraryTracks: [MediaItem] = []
    @State private var albums: [MediaItem] = []
    @State private var more: [SourceAlbums] = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow
    @State private var showsAllTracks = false

    /// Albums one source lists that the library does not hold.
    struct SourceAlbums: Identifiable, Equatable {
        let source: MediaSource
        let albums: [MediaItem]
        var id: String { source.domain }
    }

    private var artist: MediaItem { full ?? item }
    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 14, alignment: .top)]

    var body: some View {
        let tracks = topTracks.isEmpty ? libraryTracks : topTracks
        DetailPage(item: artist, glow: glow) {
            header(tracks: tracks)
            if !tracks.isEmpty {
                HStack(alignment: .firstTextBaseline) {
                    DetailSectionTitle(title: topTracks.isEmpty ? "Tracks" : "Top Tracks")
                    if tracks.count > 5 {
                        Button(showsAllTracks ? "Show Less" : "Show All") { withAnimation { showsAllTracks.toggle() } }
                            .font(.subheadline)
                            .padding(.trailing)
                    }
                }
                ForEach(tracks.prefix(showsAllTracks ? 50 : 5)) { track in
                    TrackLine(track: track, showsArtist: false) { model.play(tracks, startingAt: track) }
                }
            }
            if !albums.isEmpty {
                DetailSectionTitle(title: artist.isInLibrary ? "In Your Library" : "Albums")
                grid(albums)
            }
            ForEach(more) { group in
                DetailSectionTitle(title: "More on \(model.music.name(of: group.source))")
                grid(group.albums)
            }
            DetailState(loading: loading, failed: failed, isEmpty: tracks.isEmpty && albums.isEmpty && more.isEmpty)
            if !loading, failed == nil, tracks.isEmpty, albums.isEmpty, more.isEmpty {
                ContentUnavailableView("Nothing here yet", systemImage: "music.mic", description: Text("No source lists albums or tracks for this artist."))
            }
            AvailableOn(item: artist).padding()
        }
        .task(id: model.client != nil) { await load() }
    }

    private func header(tracks: [MediaItem]) -> some View {
        VStack(spacing: 14) {
            ItemArtwork(item: artist, size: 600) { glow = $0 }
                .frame(maxWidth: 200)
                .shadow(color: glow.opacity(0.45), radius: 28, y: 12)
            Text(artist.name)
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
            PlayButtons(
                play: { model.play(artist, option: .replace) },
                shuffle: { model.play((libraryTracks.isEmpty ? topTracks : libraryTracks).shuffled(), option: .replace) },
                radio: { model.startRadio(artist) },
                shuffleDisabled: tracks.isEmpty
            )
        }
        .padding()
    }

    private func grid(_ items: [MediaItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(items) { album in
                CoverCell(item: album, showsSource: true, caption: album.year.flatMap { $0 > 0 ? String($0) : nil })
            }
        }
        .padding(.horizontal)
    }

    private func load() async {
        guard let client = model.client else { return }
        loading = true
        defer { loading = false }
        async let top = try? client.artistTopTracks(item)
        async let own = try? client.artistTracks(item)
        let detail = (try? await client.item(uri: item.uri)) ?? item
        full = detail
        do {
            albums = try await client.artistAlbums(itemId: item.itemId, provider: item.provider).newestFirst
            failed = nil
        } catch {
            failed = error.localizedDescription
        }
        topTracks = await top ?? []
        libraryTracks = await own ?? []
        guard detail.isInLibrary else { return }
        // The library only lists what it holds; each source is asked for the rest of the discography.
        var groups: [SourceAlbums] = []
        let known = Set(albums.flatMap { $0.providerMappings.map(\.itemId) + [$0.uri] })
        for mapping in detail.providerMappings where mapping.available && !MediaSource(domain: mapping.providerDomain).isSpokenWordOnly {
            guard let listed = try? await client.artistAlbums(itemId: mapping.itemId, provider: mapping.providerInstance) else { continue }
            let extra = listed.filter { !known.contains($0.itemId) && !known.contains($0.uri) && !$0.isInLibrary }.newestFirst
            let source = MediaSource(domain: mapping.providerDomain)
            if !extra.isEmpty, !groups.contains(where: { $0.source == source }) {
                groups.append(SourceAlbums(source: source, albums: extra))
            }
        }
        more = groups
    }
}

private extension Array where Element == MediaItem {
    var newestFirst: [MediaItem] {
        enumerated().sorted { a, b in
            let left = a.element.year ?? 0, right = b.element.year ?? 0
            return left == right ? a.offset < b.offset : left > right
        }.map(\.element)
    }
}
