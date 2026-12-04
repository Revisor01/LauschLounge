import SwiftUI
import LampionKit

/// One podcast's downloads: how many of its newest episodes to keep ready and when heard ones go.
struct PodcastSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let podcast: MediaItem

    var body: some View {
        let settings = model.settings(of: podcast)
        let generalKeep = String(localized: DownloadChoice.label(model.autoDownloadCount))
        let generalRemoval = String(localized: DownloadChoice.label(model.episodeRemoval))
        let records = model.downloads.index.records.filter { ($0.podcast ?? model.feeds.podcast(of: $0.item)).uri == podcast.uri }
        NavigationStack {
            Form {
                Section {
                    Picker("Download Automatically", selection: binding(\.keep, settings)) {
                        Text("As in Settings: \(generalKeep)").tag(Int?.none)
                        ForEach(AutoDownload.choices, id: \.self) { Text(DownloadChoice.label($0)).tag(Int?.some($0)) }
                    }
                    Picker("Remove Heard Episodes", selection: binding(\.removal, settings)) {
                        Text("As in Settings: \(generalRemoval)").tag(RemovalPolicy?.none)
                        ForEach(RemovalPolicy.choices, id: \.self) { Text(DownloadChoice.label($0)).tag(RemovalPolicy?.some($0)) }
                    }
                } footer: {
                    Text("The newest episodes not yet heard are downloaded as soon as they appear. Settings applies to every podcast without its own choice.")
                }
                Section {
                    LabeledContent {
                        Text(verbatim: "\(records.count) · \(StorageView.format(records.reduce(0) { $0 + $1.bytes }))")
                    } label: {
                        Label("Downloaded", systemImage: "arrow.down.circle")
                    }
                    Button("Remove Downloads of This Podcast", role: .destructive) {
                        for record in records { model.downloads.remove(record.item) }
                    }
                    .disabled(records.isEmpty)
                }
            }
            .navigationTitle(podcast.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<PodcastSettings, Value>, _ settings: PodcastSettings) -> Binding<Value> {
        Binding {
            settings[keyPath: path]
        } set: { value in
            var changed = model.settings(of: podcast)
            changed[keyPath: path] = value
            model.setSettings(changed, of: podcast)
        }
    }
}

/// How the download choices read in pickers.
enum DownloadChoice {
    static func label(_ newest: Int) -> LocalizedStringResource {
        newest == 0 ? LocalizedStringResource("Off") : LocalizedStringResource("Newest \(String(newest))")
    }

    static func label(_ policy: RemovalPolicy) -> LocalizedStringResource {
        switch policy {
        case .never: LocalizedStringResource("Never")
        case .whenHeard: LocalizedStringResource("Once Heard")
        case .daysAfterHeard(1): LocalizedStringResource("One Day After Hearing")
        case .daysAfterHeard(let days): LocalizedStringResource("\(String(days)) Days After Hearing")
        }
    }
}
