import SwiftUI
import LauschLoungeKit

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
            Button("Download", systemImage: "arrow.down.circle") { model.download(item, collection: podcast) }
        }
    }
}
