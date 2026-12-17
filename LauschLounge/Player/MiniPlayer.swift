import SwiftUI
import LauschLoungeKit

/// The current item in one line, with play and pause.
struct MiniPlayer: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SkipSetting.forwardKey, store: ActiveProfile.defaults) private var storedForward = 30

    private var skipForward: Int { SkipSetting.forwardChoices.contains(storedForward) ? storedForward : 30 }

    var body: some View {
        if let now = model.nowPlaying {
            HStack(spacing: 12) {
                ArtworkView(url: now.artwork, mediaType: now.mediaType, cornerRadius: 6)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(now.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: model.player.failure ?? (now.isSpokenWord ? model.currentChapter()?.name : nil) ?? now.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button {
                    model.transport(.playPause)
                } label: {
                    Group {
                        if model.player.isBuffering {
                            ProgressView()
                        } else {
                            Image(systemName: model.isPlaying ? (now.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                                .font(.title3)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .frame(width: 36, height: 36)
                    .tapArea(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
                if !now.isLive {
                    Button {
                        if now.isSpokenWord { model.skip(seconds: skipForward) } else { model.transport(.next) }
                    } label: {
                        Image(systemName: now.isSpokenWord ? "goforward.\(skipForward)" : "forward.fill")
                            .font(.body)
                            .frame(width: 32, height: 36)
                            .tapArea(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(now.isSpokenWord ? Text("Forward \(skipForward) seconds") : Text("Next"))
                }
            }
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onTapGesture { model.showsNowPlaying = true }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open player") { model.showsNowPlaying = true }
        }
    }
}
