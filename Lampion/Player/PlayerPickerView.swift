import SwiftUI
import LampionKit

/// Choose the speaker, set its volume, or move what plays to another one.
struct PlayerPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.selectablePlayers.isEmpty {
                    ContentUnavailableView(
                        "No speakers",
                        systemImage: "hifispeaker.slash",
                        description: Text("Add speakers in Music Assistant under Settings › Players.")
                    )
                }
                ForEach(model.selectablePlayers) { player in
                    PlayerRow(player: player, isSelected: player.playerId == model.selectedPlayerId) {
                        model.selectedPlayerId = player.playerId
                        dismiss()
                    } moveHere: {
                        model.transfer(to: player)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Speakers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct PlayerRow: View {
    @Environment(AppModel.self) private var model
    let player: Player
    let isSelected: Bool
    let select: () -> Void
    let moveHere: () -> Void

    @State private var volume: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: player.groupMembers.count > 1 ? "hifispeaker.2" : "hifispeaker")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Theme.accent : .secondary)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.name)
                            .font(.body.weight(isSelected ? .semibold : .regular))
                        if let detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!player.available)

            if let level = player.volumeLevel, player.available {
                Slider(
                    value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }),
                    in: 0...100
                ) { editing in
                    if !editing, let target = volume {
                        model.setVolume(Int(target.rounded()), for: player.playerId)
                        volume = nil
                    }
                }
                .padding(.leading, 40)
                .accessibilityLabel(Text("Volume \(player.name)"))
            }
        }
        .opacity(player.available ? 1 : 0.45)
        .swipeActions(edge: .trailing) {
            if !isSelected, model.isPlaying, player.available {
                Button("Move here", systemImage: "arrow.right.circle", action: moveHere)
                    .tint(Theme.accent)
            }
        }
        .contextMenu {
            if !isSelected, model.isPlaying, player.available {
                Button("Continue listening here", systemImage: "arrow.right.circle", action: moveHere)
            }
        }
    }

    private var detail: String? {
        if !player.available { return String(localized: "Unavailable") }
        if player.playbackState == .playing, let title = player.currentMedia?.title { return title }
        if player.playbackState == .paused { return String(localized: "Paused") }
        return nil
    }
}

/// The upcoming items of the chosen speaker.
struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var items: [QueueItem] = []
    @State private var loading = true

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Button {
                        guard let queueId = model.currentQueue?.queueId else { return }
                        model.perform { try await $0.playIndex(queueId: queueId, queueItemId: item.queueItemId) }
                    } label: {
                        HStack(spacing: 12) {
                            ArtworkView(url: item.artwork.flatMap { model.address?.imageURL(for: $0, size: 120) }, cornerRadius: 4)
                                .frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .fontWeight(isCurrent(item) ? .semibold : .regular)
                                    .foregroundStyle(isCurrent(item) ? Theme.accent : .primary)
                                    .lineLimit(1)
                                Text(item.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text(formatDuration(item.duration))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .overlay {
                if loading { ProgressView() } else if items.isEmpty {
                    ContentUnavailableView("The queue is empty", systemImage: "list.bullet")
                }
            }
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: model.currentQueue?.currentItem?.queueItemId) { await load() }
        }
    }

    private func isCurrent(_ item: QueueItem) -> Bool {
        item.queueItemId == model.currentQueue?.currentItem?.queueItemId
    }

    private func load() async {
        defer { loading = false }
        guard let client = model.client, let queue = model.currentQueue else { return }
        let start = max(0, (queue.currentIndex ?? 0) - 2)
        items = (try? await client.queueItems(queueId: queue.queueId, limit: 200, offset: start)) ?? []
    }
}
