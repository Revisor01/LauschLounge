import SwiftUI
import LampionKit

/// The episodes on this iPhone, newest download first; they play without a connection.
struct DownloadedEpisodesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let records = model.downloads.index.records.filter { $0.item.mediaType == .podcastEpisode }
        List {
            if !records.isEmpty {
                let size = records.reduce(Int64(0)) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
                Text("\(records.count) episodes · \(size)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(records) { record in
                EpisodeRow(episode: record.item, podcast: record.podcast ?? model.feeds.podcast(of: record.item), showsPodcast: true)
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

/// The audiobooks on this iPhone, as covers.
struct DownloadedBooksView: View {
    @Environment(AppModel.self) private var model
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: Appearance.shared.cover(150)), spacing: 16, alignment: .top)] }

    var body: some View {
        let records = model.downloads.index.records.filter { $0.item.mediaType == .audiobook }
        ScrollView {
            if !records.isEmpty {
                let size = records.reduce(Int64(0)) { $0 + $1.bytes }.formatted(.byteCount(style: .file))
                Text("\(records.count) books · \(size)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(records) { AudiobookCell(item: $0.item) }
                }
                .padding(.horizontal)
            }
        }
        .overlay {
            if records.isEmpty {
                ContentUnavailableView(
                    "No downloads", systemImage: "arrow.down.circle",
                    description: Text("Open a book and load it onto the iPhone. Downloads play without a connection, also on the go.")
                )
            }
        }
        .navigationTitle("Downloaded")
    }
}
