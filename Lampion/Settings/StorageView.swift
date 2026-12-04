import SwiftUI
import LampionKit

/// What Lampion keeps on this iPhone, with its size, and a way to remove each part.
struct StorageView: View {
    @Environment(AppModel.self) private var model
    @State private var listsBytes: Int64?
    @State private var coversBytes: Int64?
    @State private var confirmsDownloads = false

    var body: some View {
        List {
            Section {
                row("Lists", systemImage: "list.bullet", bytes: listsBytes)
                Button("Remove Lists", role: .destructive) {
                    model.clearLists()
                    Task { await measure() }
                }
                .disabled(listsBytes == 0)
            } footer: {
                Text("Audiobooks, series, podcasts and episodes as last loaded, so screens fill at once. They load again from the server.")
            }
            Section {
                row("Covers", systemImage: "photo.on.rectangle", bytes: coversBytes)
                Button("Remove Covers", role: .destructive) {
                    Task {
                        await ArtworkLoader.shared.clear()
                        await measure()
                    }
                }
                .disabled(coversBytes == 0)
            } footer: {
                Text("Cover images load again when they are shown.")
            }
            Section {
                row("Downloads", systemImage: "arrow.down.circle", bytes: model.downloads.totalBytes)
                Button("Remove Downloads", role: .destructive) { confirmsDownloads = true }
                    .disabled(model.downloads.index.records.isEmpty)
            } footer: {
                Text("\(model.downloads.index.records.count) downloads for listening without the server. They stay until you remove them.")
            }
            Section {
                LabeledContent("Total") {
                    Text(Self.format((listsBytes ?? 0) + (coversBytes ?? 0) + model.downloads.totalBytes))
                }
                Button("Remove Lists and Covers", role: .destructive) {
                    Task {
                        await model.clearCaches()
                        await measure()
                    }
                }
                .disabled((listsBytes ?? 0) + (coversBytes ?? 0) == 0)
            }
        }
        .navigationTitle("Storage")
        .confirmationDialog("Remove all downloads?", isPresented: $confirmsDownloads, titleVisibility: .visible) {
            Button("Remove Downloads", role: .destructive) { model.downloads.removeAll() }
        }
        .task { await measure() }
    }

    private func row(_ title: LocalizedStringKey, systemImage: String, bytes: Int64?) -> some View {
        LabeledContent {
            if let bytes { Text(Self.format(bytes)) } else { ProgressView() }
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private func measure() async {
        let lists = model.listsSize
        listsBytes = lists
        coversBytes = await ArtworkLoader.shared.diskSize()
    }

    static func format(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
