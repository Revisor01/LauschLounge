import SwiftUI
import LampionKit

/// An episode's transcript or a song's words; the line being heard stands out and stays in view, a tap jumps there.
struct TranscriptSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    /// Song words are short lines, read at a glance.
    var isLyrics = false
    let source: String
    let load: () async throws -> Transcript?
    @State private var transcript: Transcript?
    @State private var failed = false
    @State private var follows = true

    var body: some View {
        NavigationStack {
            Group {
                if let transcript {
                    if transcript.cues.isEmpty {
                        ContentUnavailableView(isLyrics ? "No Words" : "Empty Transcript", systemImage: "text.quote")
                    } else {
                        list(transcript)
                    }
                } else if failed {
                    if isLyrics {
                        ContentUnavailableView("No Lyrics Found", systemImage: "music.note")
                    } else {
                        ContentUnavailableView("Could not load", systemImage: "exclamationmark.triangle")
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(title)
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
        .task(id: source) {
            transcript = nil
            failed = false
            do {
                if let found = try await load() { transcript = found } else { failed = true }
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
                            .font(isLyrics ? .title3 : .body)
                            .foregroundStyle(cue == current ? Theme.accent : (isLyrics && current != nil ? .secondary : .primary))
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

extension TranscriptSheet {
    /// An episode's transcript from the address its feed gives.
    init(link: TranscriptLink) {
        self.init(title: "Transcript", source: link.url.absoluteString) {
            let (data, response) = try await URLSession.shared.data(from: link.url)
            guard ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { throw URLError(.badServerResponse) }
            return Transcript.parse(data, type: link.type)
        }
    }
}
