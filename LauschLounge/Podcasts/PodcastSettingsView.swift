import SwiftUI
import LauschLoungeKit

/// One podcast's own choices: speed, intro, when an episode counts as heard, order and downloads.
struct PodcastSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let podcast: MediaItem
    @State private var notificationsDenied = false

    var body: some View {
        let settings = model.settings(of: podcast)
        let generalKeep = String(localized: DownloadChoice.label(model.autoDownloadCount))
        let generalRemoval = String(localized: DownloadChoice.label(model.episodeRemoval))
        let records = model.downloads.index.records.filter { ($0.podcast ?? model.feeds.podcast(of: $0.item)).uri == podcast.uri }
        NavigationStack {
            Form {
                Section {
                    Toggle("New Episode Notifications", isOn: Binding(
                        get: { settings.notify == true },
                        set: { on in
                            guard on else {
                                binding(\.notify, settings).wrappedValue = nil
                                return
                            }
                            Task {
                                let allowed = await EpisodeNotifications.shared.allow()
                                notificationsDenied = !allowed
                                if allowed { binding(\.notify, model.settings(of: podcast)).wrappedValue = true }
                            }
                        }
                    ))
                } footer: {
                    if notificationsDenied {
                        Text("Notifications for Listen Lounge are off in this device's Settings.")
                    } else {
                        Text("A short note when a new episode appears. The device decides how often Listen Lounge may look in the background.")
                    }
                }
                Section {
                    Picker("Speed", selection: binding(\.speed, settings)) {
                        Text("As in the Player").tag(Double?.none)
                        ForEach(AppModel.speedChoices, id: \.self) { speed in
                            Text(verbatim: speed.formatted(.number.precision(.fractionLength(0...2))) + "×").tag(Double?.some(speed))
                        }
                    }
                    Picker("Skip Intro", selection: binding(\.skipIntro, settings)) {
                        Text("Off").tag(Int?.none)
                        ForEach(Self.introChoices, id: \.self) { Text("\($0) s").tag(Int?.some($0)) }
                    }
                    Picker("Skip Outro", selection: binding(\.skipOutro, settings)) {
                        Text("Off").tag(Int?.none)
                        ForEach(Self.introChoices, id: \.self) { Text("\($0) s").tag(Int?.some($0)) }
                    }
                    Picker("Counts as Heard", selection: binding(\.finishAt, settings)) {
                        Text("As in Settings").tag(Int?.none)
                        ForEach(FinishRule.choices, id: \.self) { FinishChoice(percent: $0).tag(Int?.some($0)) }
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("An episode played from the top starts after the intro and ends before the outro, then the next one plays. Its own speed applies only to this podcast; the player's speed stays for everything else.")
                }
                Section {
                    Picker("Order", selection: binding(\.oldestFirst, settings)) {
                        Text("Newest First").tag(Bool?.none)
                        Text("Oldest First").tag(Bool?.some(true))
                    }
                    Toggle("Pin to Top", isOn: Binding(
                        get: { settings.pinned == true },
                        set: { pinned in binding(\.pinned, settings).wrappedValue = pinned ? true : nil }
                    ))
                } header: {
                    Text("Episodes")
                }
                Section {
                    Picker("Download Automatically", selection: binding(\.keep, settings)) {
                        Text("As in Settings: \(generalKeep)").tag(Int?.none)
                        ForEach(AutoDownload.choices, id: \.self) { Text(DownloadChoice.label($0)).tag(Int?.some($0)) }
                    }
                    Picker("Remove Heard Episodes", selection: binding(\.removal, settings)) {
                        Text("As in Settings: \(generalRemoval)").tag(RemovalPolicy?.none)
                        ForEach(RemovalPolicy.choices, id: \.self) { Text(DownloadChoice.label($0)).tag(RemovalPolicy?.some($0)) }
                    }
                } header: {
                    Text("Downloads")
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

    private static let introChoices = [10, 15, 30, 45, 60, 90, 120]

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
