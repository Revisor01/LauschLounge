import SwiftUI
import LauschLoungeKit

/// What plays next; drag to reorder, swipe to remove.
struct QueueEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsClear = false

    var body: some View {
        NavigationStack { content }
    }

    private var player: PhonePlayer { model.player }

    private var content: some View {
        List {
            if let current = player.entry {
                Section("Now Playing") {
                    QueueRow(entry: current, isCurrent: true)
                }
            }
            if !player.upNext.isEmpty {
                Section("Up Next") {
                    ForEach(Array(player.upNext.enumerated()), id: \.element.id) { offset, entry in
                        Button { player.jump(to: player.index + 1 + offset) } label: { QueueRow(entry: entry) }
                            .buttonStyle(.plain)
                    }
                    .onMove { source, destination in
                        let base = player.index + 1
                        player.move(from: IndexSet(source.map { $0 + base }), to: destination + base)
                    }
                    .onDelete { offsets in
                        player.remove(at: IndexSet(offsets.map { $0 + player.index + 1 }))
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if !player.isActive {
                ContentUnavailableView("Queue is empty", systemImage: "list.bullet", description: Text("Play something, or add it with Play Next."))
            }
        }
        .navigationTitle(player.entry?.collection?.name ?? String(localized: "Queue"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton().disabled(player.upNext.isEmpty)
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Clear Queue", systemImage: "trash", role: .destructive) { confirmsClear = true }
                    .disabled(!player.isActive)
                    .confirmationDialog("Clear the queue?", isPresented: $confirmsClear, titleVisibility: .visible) {
                        Button("Clear Queue", role: .destructive) { player.stop() }
                    } message: {
                        Text("Playback stops.")
                    }
            }
        }
    }
}

/// One line of the queue.
private struct QueueRow: View {
    @Environment(AppModel.self) private var model
    let entry: PhonePlayer.Entry
    var isCurrent = false

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(
                url: (entry.item.thumb ?? entry.collection?.thumb).flatMap { model.imageURL(for: $0, size: 120) },
                mediaType: entry.item.mediaType, cornerRadius: 4
            )
            .frame(width: 44, height: 44)
            .overlay { CoverStatus(item: entry.item, cornerRadius: 4) }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.item.name)
                    .lineLimit(1)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                let subtitle = model.subtitle(of: entry)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let duration = entry.item.duration {
                Text(formatDuration(duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
