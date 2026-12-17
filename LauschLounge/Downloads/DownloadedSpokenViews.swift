import SwiftUI
import LauschLoungeKit

/// One line in the downloaded lists, alike for music, books and episodes.
struct DownloadedLine<Cover: View>: View {
    let title: String
    let subtitle: String
    let detail: Text
    @ViewBuilder let cover: Cover

    var body: some View {
        HStack(spacing: 12) {
            cover.frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                detail
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// The count and size above a downloaded list.
struct DownloadedSummary: View {
    let text: Text

    var body: some View {
        text
            .font(.footnote)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
    }
}

/// The episodes on this iPhone, newest download first; they play without a connection.
struct DownloadedEpisodesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let records = model.downloads.index.records.filter { $0.item.mediaType == .podcastEpisode }
        List {
            if !records.isEmpty {
                let size = records.reduce(Int64(0)) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
                DownloadedSummary(text: Text("\(records.count) episodes · \(size)"))
            }
            ForEach(records) { record in
                let podcast = record.podcast ?? model.feeds.podcast(of: record.item)
                NavigationLink {
                    EpisodeDetailView(episode: record.item, podcast: podcast)
                } label: {
                    DownloadedLine(title: record.item.name, subtitle: podcast.name, detail: Text(record.bytes.formatted(.byteCount(style: .file)))) {
                        ArtworkView(
                            url: (record.item.thumb ?? podcast.thumb).flatMap { model.imageURL(for: $0, size: 160) },
                            fallbackURL: podcast.thumb.flatMap { model.imageURL(for: $0, size: 160) },
                            mediaType: .podcastEpisode, cornerRadius: 6
                        )
                        .overlay { CoverStatus(item: record.item, cornerRadius: 6, showsSource: false) }
                    }
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) { model.downloads.remove(record.item) }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No downloads", systemImage: "arrow.down.circle",
                    description: Text("Swipe right on an episode or open it to download. Downloads play without a connection, also on the go.")
                )
            }
        }
        .navigationTitle("Downloaded")
    }
}

/// The audiobooks on this iPhone, in the same list as music and episodes.
struct DownloadedBooksView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let records = model.downloads.index.records.filter { $0.item.mediaType == .audiobook }
        List {
            if !records.isEmpty {
                let size = records.reduce(Int64(0)) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
                DownloadedSummary(text: Text("\(records.count) books · \(size)"))
            }
            ForEach(records) { record in
                NavigationLink {
                    AudiobookDetailView(item: record.item)
                } label: {
                    DownloadedLine(title: record.item.name, subtitle: record.item.authors.joined(separator: ", "), detail: Text(record.bytes.formatted(.byteCount(style: .file)))) {
                        ItemArtwork(item: record.item, size: 160, cornerRadius: 6, showsSource: false)
                    }
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) { model.downloads.remove(record.item) }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No downloads", systemImage: "arrow.down.circle",
                    description: Text("Open a book and load it onto this device. Downloads play without a connection, also on the go.")
                )
            }
        }
        .navigationTitle("Downloaded")
    }
}
