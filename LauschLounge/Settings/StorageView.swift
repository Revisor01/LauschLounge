import SwiftUI
import LauschLoungeKit

/// What Lausch Lounge keeps on this iPhone, per kind of media, with its settings and a way to remove each part.
struct StorageView: View {
    @Environment(AppModel.self) private var model
    @State private var listsBytes: Int64?
    @State private var coversBytes: Int64?
    @State private var detailsBytes: Int64?
    @State private var confirming: MediaType?
    @State private var coverLimit = ArtworkLoader.limitMB

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                downloaded(.track)
                removeButton(.track, "Remove Music Downloads")
            } header: {
                Text("Music")
            }
            Section {
                downloaded(.audiobook)
                Toggle("Remove Finished Books", isOn: $model.removesFinishedBooks)
                removeButton(.audiobook, "Remove Audiobook Downloads")
            } header: {
                Text("Audiobooks")
            } footer: {
                Text("A book heard to the end, or marked as finished, leaves this device on its own when this is on.")
            }
            Section {
                downloaded(.podcastEpisode)
                Picker("Download Automatically", selection: $model.autoDownloadCount) {
                    ForEach(AutoDownload.choices, id: \.self) { Text(DownloadChoice.label($0)).tag($0) }
                }
                if model.autoDownloadCount > 0 {
                    Toggle("Only over Wi-Fi", isOn: $model.autoDownloadWiFiOnly)
                }
                Picker("Remove Heard Episodes", selection: $model.episodeRemoval) {
                    ForEach(RemovalPolicy.choices, id: \.self) { Text(DownloadChoice.label($0)).tag($0) }
                }
                removeButton(.podcastEpisode, "Remove Podcast Downloads")
            } header: {
                Text("Podcasts")
            } footer: {
                Text("Per podcast, the newest episodes not yet heard are downloaded as soon as they appear, also in the background now and then. Episodes you have heard are not downloaded again. Each podcast can choose differently in its menu.")
            }
            Section {
                row("Lists", systemImage: "list.bullet", bytes: listsBytes)
                Button("Remove Lists", role: .destructive) {
                    model.clearLists()
                    Task { await measure() }
                }
                .disabled(listsBytes == 0)
                row("Covers", systemImage: "photo.on.rectangle", bytes: coversBytes)
                Button("Remove Covers", role: .destructive) {
                    Task {
                        await ArtworkLoader.shared.clear()
                        await measure()
                    }
                }
                .disabled(coversBytes == 0)
                Picker("Covers Up To", selection: Binding(
                    get: { coverLimit },
                    set: { value in
                        coverLimit = value
                        UserDefaults.standard.set(value, forKey: ArtworkLoader.limitKey)
                        Task {
                            await ArtworkLoader.shared.trim()
                            await measure()
                        }
                    }
                )) {
                    ForEach(ArtworkLoader.limitChoices, id: \.self) { megabytes in
                        if megabytes == 0 {
                            Text("No Limit").tag(megabytes)
                        } else {
                            Text(Self.format(Int64(megabytes) * 1_000_000)).tag(megabytes)
                        }
                    }
                }
                if model.showsAudiobooks {
                    LabeledContent {
                        if let progress = model.books.detailsProgress {
                            Text("\(progress.done) of \(progress.total)").monospacedDigit()
                        } else if let detailsBytes {
                            Text(verbatim: "\(model.books.detailsCount) · \(Self.format(detailsBytes))")
                        } else {
                            ProgressView()
                        }
                    } label: {
                        Label("Book Details", systemImage: "book.closed")
                    }
                    Button("Renew Book Details") {
                        model.books.renewDetails()
                        Task { await measure() }
                    }
                    .disabled(model.books.detailsProgress != nil)
                }
            } header: {
                Text("Lists and Covers")
            } footer: {
                Text("Audiobooks, series, music shelves and lists and covers as last loaded, so screens fill at once and refresh in the background. They load again from their sources. Book details are the chapters and files of every audiobook, kept so books open at once and without a connection.")
            }
            Section {
                LabeledContent("Total") {
                    Text(Self.format((listsBytes ?? 0) + (coversBytes ?? 0) + (detailsBytes ?? 0) + model.downloads.totalBytes))
                }
            } footer: {
                Text("Downloads stay out of the iCloud backup of this device: they come again from your servers, and the backup stays small.")
            }
        }
        .navigationTitle("Storage")
        .confirmationDialog(
            "Remove these downloads?",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible,
            presenting: confirming
        ) { kind in
            Button("Remove", role: .destructive) {
                for record in model.downloads.index.records(of: kind) { model.downloads.remove(record.item) }
            }
        }
        .task { await measure() }
        .onChange(of: model.books.detailsProgress == nil) { Task { await measure() } }
    }

    private func downloaded(_ kind: MediaType) -> some View {
        let count = model.downloads.index.records(of: kind).count
        let size = Self.format(model.downloads.index.bytes(of: kind))
        return LabeledContent {
            Text(verbatim: "\(count) · \(size)")
        } label: {
            Label("Downloaded", systemImage: "arrow.down.circle")
        }
    }

    private func removeButton(_ kind: MediaType, _ title: LocalizedStringKey) -> some View {
        Button(title, role: .destructive) { confirming = kind }
            .disabled(model.downloads.index.records(of: kind).isEmpty)
    }

    private func row(_ title: LocalizedStringKey, systemImage: String, bytes: Int64?) -> some View {
        LabeledContent {
            if let bytes { Text(Self.format(bytes)) } else { ProgressView() }
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private func measure() async {
        listsBytes = model.listsSize
        coversBytes = await ArtworkLoader.shared.diskSize()
        detailsBytes = model.books.detailsSize
    }

    static func format(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}
