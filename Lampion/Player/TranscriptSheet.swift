import SwiftUI
import LampionKit

/// The episode's transcript; the passage being spoken stands out and stays in view, a tap jumps there.
struct TranscriptSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let link: TranscriptLink
    @State private var transcript: Transcript?
    @State private var failed = false
    @State private var follows = true

    var body: some View {
        NavigationStack {
            Group {
                if let transcript {
                    if transcript.cues.isEmpty {
                        ContentUnavailableView("Empty Transcript", systemImage: "text.quote")
                    } else {
                        list(transcript)
                    }
                } else if failed {
                    ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle")
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Transcript")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if transcript?.isTimed == true {
                    ToolbarItem(placement: .topBarLeading) {
                        Toggle(isOn: $follows) { Label("Follow Playback", systemImage: "text.line.first.and.arrowtriangle.forward") }
                            .toggleStyle(.button)
                    }
                }
            }
        }
        .task(id: link.url) {
            do {
                let (data, response) = try await URLSession.shared.data(from: link.url)
                guard ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { throw URLError(.badServerResponse) }
                transcript = Transcript.parse(data, type: link.type)
            } catch {
                failed = true
            }
        }
    }

    private func list(_ transcript: Transcript) -> some View {
        let current = transcript.cue(at: model.position)
        return ScrollViewReader { proxy in
            List(transcript.cues) { cue in
                Button {
                    if let start = cue.start { model.seek(to: start) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        if let speaker = cue.speaker, !speaker.isEmpty {
                            Text(verbatim: speaker)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text(verbatim: cue.text)
                            .foregroundStyle(cue == current ? Theme.accent : .primary)
                            .fontWeight(cue == current ? .semibold : .regular)
                    }
                }
                .buttonStyle(.plain)
                .disabled(cue.start == nil)
                .id(cue.id)
            }
            .listStyle(.plain)
            .onChange(of: current?.id) { _, id in
                guard follows, let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
            .onAppear {
                if let id = current?.id { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}
