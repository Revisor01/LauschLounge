import SwiftUI
import LampionKit

/// Loads an album or playlist onto the iPhone and shows how far it got; nothing when none of it comes from Plex.
struct CollectionDownloadButton: View {
    @Environment(AppModel.self) private var model
    let tracks: [MediaItem]
    let collection: MediaItem

    var body: some View {
        let state = model.downloadState(of: tracks)
        if state.total > 0 {
            if state.done == state.total {
                Menu {
                    Button("Remove Download", systemImage: "trash", role: .destructive) { model.removeDownloads(tracks) }
                } label: {
                    Label("Downloaded", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            } else if state.loading > 0 {
                HStack(spacing: 10) {
                    ProgressRing(state: .inProgress(share))
                        .accessibilityHidden(true)
                    Text("\(state.done) of \(state.total) downloaded")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(state.done)))
                    Button("Cancel", systemImage: "xmark.circle.fill") {
                        for track in tracks where model.downloads.isDownloading(track) { model.downloads.cancel(track) }
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                }
                .animation(.default, value: state.done)
            } else if model.plex.isSignedIn {
                Button {
                    model.downloadFromPlex(tracks, collection: collection)
                } label: {
                    Label(state.done == 0 ? LocalizedStringKey("Download") : LocalizedStringKey("Download the Rest"), systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .sensoryFeedback(.start, trigger: state.loading > 0)
            } else {
                Text("To download music, sign in to Plex in Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Finished tracks count whole, running ones by their share.
    private var share: Double {
        let loadable = tracks.filter { $0.plexRatingKey != nil || model.downloads.record(for: $0) != nil }
        guard !loadable.isEmpty else { return 0 }
        let sum = loadable.reduce(0.0) { total, track in
            if model.downloads.record(for: track) != nil { return total + 1 }
            return total + (model.downloads.progress[track.uri] ?? 0)
        }
        return sum / Double(loadable.count)
    }
}

/// Everything loaded onto this iPhone, by album or playlist; plays without the server.
struct DownloadedMusicView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let collections = model.downloadedMusic
        let all = collections.flatMap(\.records)
        List {
            if !all.isEmpty {
                Section {
                    PlayButtons(
                        play: { model.playDownloaded(all) },
                        shuffle: { model.playDownloaded(all, shuffled: true) }
                    )
                    .listRowSeparator(.hidden)
                    Text("\(all.count) tracks · \(all.reduce(Int64(0)) { $0 + $1.bytes }.formatted(.byteCount(style: .file)))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }
            ForEach(collections) { group in
                NavigationLink {
                    DownloadedCollectionView(id: group.id)
                } label: {
                    CollectionRow(group: group)
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        model.removeDownloads(group.records.map(\.item))
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Downloaded")
        .overlay {
            if all.isEmpty {
                ContentUnavailableView(
                    "No music downloaded", systemImage: "arrow.down.circle",
                    description: Text("Open an album or playlist from Plex and tap Download. It then plays without the server, also on the go.")
                )
            }
        }
    }
}

private struct CollectionRow: View {
    @Environment(AppModel.self) private var model
    let group: DownloadedCollection

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: group.artwork.flatMap { model.address?.imageURL(for: $0, size: 160) }, mediaType: .album, cornerRadius: 6)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title).lineLimit(1)
                Text(group.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("\(group.records.count) tracks · \(group.bytes.formatted(.byteCount(style: .file)))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// One downloaded album or playlist with its tracks.
struct DownloadedCollectionView: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        if let group = model.downloadedMusic.first(where: { $0.id == id }) {
            List {
                Section {
                    VStack(spacing: 12) {
                        ArtworkView(url: group.artwork.flatMap { model.address?.imageURL(for: $0, size: 600) }, mediaType: .album, cornerRadius: 14)
                            .frame(maxWidth: 220)
                        Text(group.title)
                            .font(.title3.weight(.bold))
                            .multilineTextAlignment(.center)
                        if !group.subtitle.isEmpty {
                            Text(group.subtitle).foregroundStyle(.secondary)
                        }
                        PlayButtons(
                            play: { model.playDownloaded(group.records) },
                            shuffle: { model.playDownloaded(group.records, shuffled: true) }
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                }
                ForEach(Array(group.records.enumerated()), id: \.element.id) { index, record in
                    Button {
                        model.playDownloaded(group.records, startingAt: index)
                    } label: {
                        TrackRow(item: record.item, numbered: true)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Remove", systemImage: "trash", role: .destructive) { model.downloads.remove(record.item) }
                    }
                }
            }
            .listStyle(.plain)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Removed", systemImage: "trash")
        }
    }
}

/// Downloaded albums and playlists on the music start screen, with a quick shuffle of all of them.
struct DownloadedShelf: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let collections = model.downloadedMusic
        if !collections.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Downloaded").font(.title3.weight(.semibold))
                    Spacer()
                    NavigationLink("Show All") { DownloadedMusicView() }
                        .font(.subheadline)
                }
                .padding(.horizontal)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        Button {
                            model.playDownloaded(collections.flatMap(\.records), shuffled: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay {
                                        Image(systemName: "shuffle")
                                            .font(.system(size: 40, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                Text("Shuffle All").font(.subheadline).lineLimit(1)
                                Text("Without the server").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 140)
                        }
                        .buttonStyle(.plain)
                        ForEach(collections.prefix(12)) { group in
                            NavigationLink {
                                DownloadedCollectionView(id: group.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(url: group.artwork.flatMap { model.address?.imageURL(for: $0, size: 300) }, mediaType: .album, cornerRadius: 8)
                                        .aspectRatio(1, contentMode: .fit)
                                    Text(group.title).font(.subheadline).lineLimit(1)
                                    Text(group.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: 140)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }
}
