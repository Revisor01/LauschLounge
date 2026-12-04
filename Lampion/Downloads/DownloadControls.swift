import SwiftUI
import LampionKit

/// A small sign in a list row: loading, loaded, or failed.
struct DownloadBadge: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem

    var body: some View {
        let downloads = model.downloads
        if let share = downloads.progress[item.uri] {
            ProgressView(value: share)
                .progressViewStyle(.circular)
                .controlSize(.mini)
                .accessibilityLabel("Downloading")
        } else if downloads.record(for: item) != nil {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Downloaded")
        } else if downloads.failures[item.uri] != nil {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(.red)
                .accessibilityLabel("Download failed")
        }
    }
}

/// Download, cancel or remove, for menus and swipe actions; empty when the item cannot be loaded.
struct DownloadActions: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let podcast: MediaItem?

    var body: some View {
        let downloads = model.downloads
        if downloads.isDownloading(item) {
            Button("Cancel Download", systemImage: "xmark.circle") { downloads.cancel(item) }
        } else if downloads.record(for: item) != nil {
            Button("Remove Download", systemImage: "trash", role: .destructive) { downloads.remove(item) }
        } else if model.canDownload(item) {
            Button("Download", systemImage: "arrow.down.circle") { model.download(item, podcast: podcast) }
        }
    }
}

/// The download state of one item with the matching button, for its own page.
struct DownloadStatusRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let podcast: MediaItem?

    var body: some View {
        let downloads = model.downloads
        if let share = downloads.progress[item.uri] {
            HStack(spacing: 12) {
                ProgressView(value: share).tint(Theme.accent)
                Text(share.formatted(.percent.precision(.fractionLength(0))))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button("Cancel", systemImage: "xmark.circle.fill") { downloads.cancel(item) }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        } else if let record = downloads.record(for: item) {
            HStack {
                Label {
                    Text("Downloaded · \(record.bytes.formatted(.byteCount(style: .file)))")
                } icon: {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
                }
                .font(.footnote)
                Spacer()
                Button("Remove", role: .destructive) { downloads.remove(item) }
                    .font(.footnote)
            }
        } else if model.canDownload(item) {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    model.download(item, podcast: podcast)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle")
                        Text("Download")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                if let failure = downloads.failures[item.uri] {
                    Text(failure)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } else if item.audiobookshelfId != nil {
            Text("To download books, add your Audiobookshelf key in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
