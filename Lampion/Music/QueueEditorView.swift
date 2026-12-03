import SwiftUI
import LampionKit

/// What plays next on the chosen speaker; drag to reorder, swipe to remove.
struct QueueEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var current: QueueItem?
    @State private var upcoming: [QueueItem] = []
    @State private var loading = true
    @State private var confirmsClear = false

    private struct Key: Hashable {
        let queueId: String?
        let count: Int
        let index: Int?
        let shuffled: Bool
        let connected: Bool
    }

    var body: some View {
        NavigationStack { content }
    }

    private var content: some View {
        let queue = model.currentQueue
        return List {
            if let current {
                Section("Now Playing") {
                    QueueRow(item: current, isCurrent: true)
                }
            }
            if !upcoming.isEmpty {
                Section("Up Next") {
                    ForEach(upcoming) { item in
                        Button { jump(to: item) } label: { QueueRow(item: item) }
                            .buttonStyle(.plain)
                    }
                    .onMove(perform: move)
                    .onDelete(perform: delete)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if current == nil, upcoming.isEmpty {
                if loading, queue != nil {
                    ProgressView()
                } else {
                    ContentUnavailableView("Queue is empty", systemImage: "list.bullet", description: Text("Play something, or add it with Play Next."))
                }
            }
        }
        .navigationTitle(queue?.displayName ?? String(localized: "Queue"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton().disabled(upcoming.isEmpty)
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Clear Queue", systemImage: "trash", role: .destructive) { confirmsClear = true }
                    .disabled(current == nil && upcoming.isEmpty)
            }
        }
        .confirmationDialog("Clear the queue?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Clear Queue", role: .destructive) { clear() }
        } message: {
            Text("Playback on this speaker stops.")
        }
        .task(id: Key(queueId: queue?.queueId, count: queue?.itemCount ?? 0, index: queue?.currentIndex, shuffled: queue?.shuffleEnabled ?? false, connected: model.client != nil)) {
            await load()
        }
    }

    private func load() async {
        guard let client = model.client, let queue = model.currentQueue else { loading = false; current = nil; upcoming = []; return }
        loading = true
        defer { loading = false }
        let start = max(queue.currentIndex ?? 0, 0)
        guard let items = try? await client.queueItems(queueId: queue.queueId, limit: 300, offset: start) else { return }
        if queue.currentIndex != nil, let first = items.first {
            current = first
            upcoming = Array(items.dropFirst())
        } else {
            current = nil
            upcoming = items
        }
    }

    private func jump(to item: QueueItem) {
        guard let queueId = model.currentQueue?.queueId else { return }
        model.perform { try await $0.playIndex(queueId: queueId, queueItemId: item.queueItemId) }
    }

    private func move(from source: IndexSet, to destination: Int) {
        guard let queueId = model.currentQueue?.queueId, let from = source.first else { return }
        let target = destination > from ? destination - 1 : destination
        let shift = target - from
        guard shift != 0 else { return }
        let item = upcoming[from]
        upcoming.move(fromOffsets: source, toOffset: destination)
        model.perform { try await $0.moveQueueItem(queueId: queueId, queueItemId: item.queueItemId, shift: shift) }
    }

    private func delete(at offsets: IndexSet) {
        guard let queueId = model.currentQueue?.queueId else { return }
        let removed = offsets.map { upcoming[$0] }
        upcoming.remove(atOffsets: offsets)
        model.perform { client in
            for item in removed { try await client.deleteQueueItem(queueId: queueId, queueItemId: item.queueItemId) }
        }
    }

    private func clear() {
        guard let queueId = model.currentQueue?.queueId else { return }
        current = nil
        upcoming = []
        model.perform { try await $0.clearQueue(queueId: queueId) }
    }
}

/// One line of the queue.
private struct QueueRow: View {
    @Environment(AppModel.self) private var model
    let item: QueueItem
    var isCurrent = false

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(
                url: item.artwork.flatMap { model.address?.imageURL(for: $0, size: 120) },
                mediaType: item.mediaItem?.mediaType ?? .track, cornerRadius: 4
            )
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let media = item.mediaItem { SourceBadges(item: media, size: 14) }
            Text(formatDuration(item.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
