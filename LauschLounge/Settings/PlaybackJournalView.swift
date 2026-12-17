import SwiftUI
import LauschLoungeKit

/// The playback journal: when playback started, stopped and why, newest first.
struct PlaybackJournalView: View {
    private var recorder: PlaybackRecorder { .shared }

    var body: some View {
        let entries = Array(recorder.journal.entries.reversed())
        List {
            Section {
                ForEach(entries.indices, id: \.self) { index in
                    let entry = entries[index]
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: Self.symbol(entry.kind))
                            .foregroundStyle(Self.isTrouble(entry.kind) ? .orange : Theme.accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.detail)
                                .font(.subheadline)
                            Text(entry.date, format: .dateTime.day().month().hour().minute().second())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Listen Lounge notes here when playback starts, stops or is interrupted, and why. Nothing leaves this device unless you share it.")
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("Nothing noted yet", systemImage: "list.bullet.rectangle", description: Text("Play something; starts, stops and interruptions show up here."))
            }
        }
        .navigationTitle("Playback Journal")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: recorder.journal.text()) { Label("Share", systemImage: "square.and.arrow.up") }
                    .disabled(entries.isEmpty)
            }
            ToolbarItem(placement: .bottomBar) {
                Button("Clear Journal", role: .destructive) { recorder.clear() }
                    .disabled(entries.isEmpty)
            }
        }
    }

    private static func symbol(_ kind: PlaybackJournal.Kind) -> String {
        switch kind {
        case .started: "play.circle"
        case .resumed: "play"
        case .paused: "pause"
        case .ended: "checkmark.circle"
        case .stalled: "hourglass"
        case .failed: "exclamationmark.triangle"
        case .interrupted: "phone.arrow.down.left"
        case .route: "airplayaudio"
        case .app: "iphone"
        }
    }

    private static func isTrouble(_ kind: PlaybackJournal.Kind) -> Bool {
        kind == .failed || kind == .stalled || kind == .interrupted
    }
}
