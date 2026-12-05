import SwiftUI
import LampionKit

/// An album: cover in its own light, year, artist, tracks by disc.
struct AlbumDetailView: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    @State private var tracks: [MediaItem] = []
    @State private var popular: Set<String> = []
    @State private var loading = true
    @State private var failed: String?
    @State private var glow = Theme.glow
    @State private var listenings: [PlexMusicStore.Listening] = []

    private var album: MediaItem { item }

    var body: some View {
        let discs = DiscGroup.group(tracks)
        let albumArtists = album.artists.map(\.name)
        DetailPage(item: album, glow: glow) {
            header
            ForEach(discs) { disc in
                if discs.count > 1 {
                    Label("Disc \(disc.disc)", systemImage: "opticaldisc")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                }
                ForEach(disc.tracks) { track in
                    TrackLine(track: track, numbered: true, showsArtist: track.artists.map(\.name) != albumArtists, popular: popular.contains(track.uri)) {
                        model.play(collection: album, tracks: tracks, startingAt: track)
                    }
                }
            }
            DetailState(loading: loading, failed: failed, isEmpty: tracks.isEmpty)
            if !tracks.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(tracks.count) tracks · \(totalDuration(tracks))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    AvailableOn(item: album)
                    ItemHistorySection(events: history)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
        .task { await load() }
        .task(id: album.uri) {
            if album.provider == "plex" { listenings = await model.plexMusic.listenings(of: album) }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            ItemArtwork(item: album, size: 600, cornerRadius: 14) { glow = $0 }
                .frame(maxWidth: 260)
                .shadow(color: glow.opacity(0.45), radius: 28, y: 12)
            VStack(spacing: 4) {
                Text(album.name)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    ForEach(album.artists, id: \.self) { artist in
                        NavigationLink(value: MediaItem(reference: artist, as: .artist)) {
                            Text(artist.name).foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.body.weight(.medium))
                .lineLimit(1)
            }
            PlayButtons(
                play: { model.play(collection: album, tracks: tracks) },
                shuffle: { model.play(collection: album, tracks: tracks, shuffle: true) },
                shuffleDisabled: tracks.isEmpty,
                duration: tracks.compactMap(\.duration).reduce(0, +)
            ) {
                if album.provider != Spotify.provider { CollectionDownloadIconButton(tracks: tracks, collection: album) }
            }
            .disabled(tracks.isEmpty)
            facts
        }
        .padding()
    }

    /// Year, length, genres and how often its tracks were heard, as small tiles.
    private var facts: some View {
        let total = tracks.compactMap(\.duration).reduce(0, +)
        let heard = tracks.compactMap { model.history.entry(for: $0.uri) }
        let bytes = tracks.compactMap(\.details.bytes).reduce(0, +)
        let plays = album.details.plays ?? tracks.compactMap(\.details.plays).max()
        let lastPlayed = (heard.map(\.lastPlayed) + [album.details.lastPlayed].compactMap { $0 } + tracks.compactMap(\.details.lastPlayed)).max()
        let genres = album.details.genres
        return FactRow {
            if let year = album.year, year > 0 { FactTile(label: "Released", value: String(year)) }
            if !tracks.isEmpty { FactTile(label: "Tracks", value: String(tracks.count)) }
            if total > 0 { FactTile(label: "Duration", value: formatSpan(total)) }
            if bytes > 0 { FactTile(label: "Size", value: formatBytes(bytes)) }
            if !genres.isEmpty { FactTile(label: genres.count == 1 ? "Genre" : "Genres", value: genres.joined(separator: ", ")) }
            if let plays, plays > 0 { FactTile(label: "Played", value: "\(plays)×") }
            if let lastPlayed { FactTile(label: "Last Played", value: formatDay(lastPlayed)) }
            if let added = album.details.added { FactTile(label: "Added", value: formatDay(added)) }
        }
    }

    /// Added and every listening on any device; without the server's plays, the last play and this iPhone's.
    private var history: [HistoryEvent] {
        var events = HistoryEvent.added(album.details.added ?? tracks.compactMap(\.details.added).min())
        if !listenings.isEmpty { return events + listenings.map(HistoryEvent.init) }
        if let last = album.details.lastPlayed ?? tracks.compactMap(\.details.lastPlayed).max() {
            events.append(HistoryEvent(date: last, symbol: "hifispeaker", text: Text("Last played on any player")))
        }
        for track in tracks {
            if let entry = model.ownHistoryEntry(for: track.uri) {
                events.append(HistoryEvent(date: entry.lastPlayed, symbol: "iphone", text: Text("Played on this iPhone: \(track.name)")))
            }
        }
        return events
    }

    private func load() async {
        guard tracks.isEmpty else { return }
        loading = true
        defer { loading = false }
        do {
            tracks = try await model.music.tracks(of: item)
            model.noteTracks(tracks, of: item)
            popular = Popularity.popular(tracks)
            failed = nil
        } catch {
            failed = MusicLibrary.message(error)
        }
    }
}
