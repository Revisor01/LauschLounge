import SwiftUI
import LampionKit

/// The current item in one line, with play and pause.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SkipSetting.forwardKey) private var storedForward = 30

    private var skipForward: Int { SkipSetting.forwardChoices.contains(storedForward) ? storedForward : 30 }

    var body: some View {
        if model.isStartingPlayback, !model.offlineInFront {
            starting
        } else if let now = model.nowPlaying {
            HStack(spacing: 12) {
                ArtworkView(url: now.artwork, mediaType: now.mediaType, cornerRadius: 6)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(now.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: model.offlineInFront ? now.subtitle : (now.isSpokenWord ? model.currentChapter()?.name : nil) ?? model.selectedPlayer?.name ?? now.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button {
                    model.transport(.playPause)
                } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
                Button {
                    if now.isSpokenWord { model.skip(seconds: skipForward) } else { model.transport(.next) }
                } label: {
                    Image(systemName: now.isSpokenWord ? "goforward.\(skipForward)" : "forward.fill")
                        .font(.body)
                        .frame(width: 32, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(now.isSpokenWord ? Text("Forward 30 seconds") : Text("Next"))
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { model.showsNowPlaying = true }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open player") { model.showsNowPlaying = true }
            .task(id: model.currentSpokenMedia?.uri) { await model.loadSpokenItem() }
        }
    }

    /// Streaming sources can take long to start, so the tap shows at once and further taps wait.
    private var starting: some View {
        HStack(spacing: 12) {
            ProgressView()
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("Starting…")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let name = model.selectedPlayer?.name {
                    Text(verbatim: name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}
