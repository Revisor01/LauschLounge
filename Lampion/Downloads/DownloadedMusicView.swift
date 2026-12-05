import SwiftUI
import LampionKit

/// Loads an album or playlist onto the iPhone and shows how far it got; nothing when none of it can be loaded.
/// The square load button beside Play, as on a book: load all, the share while it runs, or loaded with a menu to remove.
struct CollectionDownloadIconButton: View {
    @Environment(AppModel.self) private var model
    let tracks: [MediaItem]
    let collection: MediaItem

    var body: some View {
        let state = model.downloadState(of: tracks)
        if state.total > 0 {
            if state.done == state.total {
                let size = model.downloadedBytes(of: tracks).formatted(.byteCount(style: .file))
                Menu {
                    Text("Downloaded · \(size)")
                    Button("Remove Download", systemImage: "trash", role: .destructive) { model.removeDownloads(tracks) }
                } label: {
                    SideButton { Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent) }
                }
                .accessibilityLabel(Text("Downloaded"))
            } else if state.loading > 0 {
                Button {
                    for track in tracks where model.downloads.isDownloading(track) { model.downloads.cancel(track) }
                } label: {
                    SideButton {
                        ZStack {
                            Circle().stroke(Theme.accent.opacity(0.25), lineWidth: 3)
                            Circle().trim(from: 0, to: model.downloadShare(of: tracks))
                                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                            Image(systemName: "stop.fill").font(.caption2).foregroundStyle(Theme.accent)
                        }
                        .frame(width: 24, height: 24)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Cancel Download"))
                .accessibilityValue(Text("\(state.done) of \(state.total) downloaded"))
            } else {
                Button { model.downloadAll(tracks, collection: collection) } label: {
                    SideButton {
                        Image(systemName: state.done == 0 ? "arrow.down.circle" : "arrow.down.circle.dotted").foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.start, trigger: state.loading > 0)
                .accessibilityLabel(state.done == 0 ? Text("Download") : Text("Download the Rest"))
            }
        }
    }
}

/// Everything loaded onto this iPhone, by album or playlist; plays without a connection.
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
                    .labelStyle(.iconOnly)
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
            ArtworkView(url: group.artwork.flatMap { model.imageURL(for: $0, size: 160) }, mediaType: .album, cornerRadius: 6)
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
                        ArtworkView(url: group.artwork.flatMap { model.imageURL(for: $0, size: 600) }, mediaType: .album, cornerRadius: 14)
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
                            .labelStyle(.iconOnly)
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
                            .frame(width: Appearance.shared.cover(140))
                        }
                        .buttonStyle(.plain)
                        ForEach(collections.prefix(12)) { group in
                            NavigationLink {
                                DownloadedCollectionView(id: group.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkView(url: group.artwork.flatMap { model.imageURL(for: $0, size: 300) }, mediaType: .album, cornerRadius: 8)
                                        .aspectRatio(1, contentMode: .fit)
                                    Text(group.title).font(.subheadline).lineLimit(1)
                                    Text(group.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                .frame(width: Appearance.shared.cover(140))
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
