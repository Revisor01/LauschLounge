import SwiftUI
import LampionKit

/// Large artwork, position, transport and volume of the chosen speaker.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var glow = Theme.glow
    @State private var scrubbing: Double?
    @State private var volume: Double?
    @State private var showsQueue = false
    @State private var showsPicker = false

    var body: some View {
        ZStack {
            LanternGlow(color: glow)
            if let now = model.nowPlaying {
                content(now)
            } else {
                ContentUnavailableView("Nothing is playing", systemImage: "music.note", description: Text("Choose something in the library."))
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsQueue) { QueueView() }
        .sheet(isPresented: $showsPicker) {
            PlayerPickerView().presentationDetents([.medium, .large])
        }
    }

    private func content(_ now: NowPlaying) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            ArtworkView(url: now.artwork, mediaType: now.mediaType, cornerRadius: 14) { glow = $0 }
                .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
                .scaleEffect(model.isPlaying ? 1 : 0.9)
                .animation(.spring(duration: 0.45, bounce: 0.2), value: model.isPlaying)
                .padding(.horizontal, 8)

            VStack(alignment: .leading, spacing: 4) {
                Text(now.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                Text(now.subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            progress(now)
            transport(now)
            volumeRow
            bottomBar
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func progress(_ now: NowPlaying) -> some View {
        if let duration = now.duration, duration > 0 {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let position = scrubbing ?? model.currentQueue?.position(at: context.date) ?? 0
                VStack(spacing: 4) {
                    Slider(
                        value: Binding(get: { position }, set: { scrubbing = $0 }),
                        in: 0...duration
                    ) { editing in
                        if !editing, let target = scrubbing {
                            model.seek(to: target)
                            scrubbing = nil
                        }
                    }
                    .accessibilityLabel("Position")
                    .accessibilityValue(formatDuration(position))
                    HStack {
                        Text(formatDuration(position))
                        Spacer()
                        Text("-" + formatDuration(max(0, duration - position)))
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func transport(_ now: NowPlaying) -> some View {
        HStack {
            Spacer()
            if now.isSpokenWord {
                transportButton("gobackward.15", label: "Back 15 seconds") { model.skip(seconds: -15) }
            } else {
                transportButton("backward.fill", label: "Previous") { model.transport(.previous) }
            }
            Spacer()
            Button {
                model.transport(.playPause)
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 44))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 72, height: 72)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
            Spacer()
            if now.isSpokenWord {
                transportButton("goforward.30", label: "Forward 30 seconds") { model.skip(seconds: 30) }
            } else {
                transportButton("forward.fill", label: "Next") { model.transport(.next) }
            }
            Spacer()
        }
    }

    private func transportButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title)
                .frame(width: 56, height: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var volumeRow: some View {
        if let player = model.selectedPlayer, let level = player.volumeLevel {
            HStack(spacing: 12) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }),
                    in: 0...100
                ) { editing in
                    if !editing, let target = volume {
                        model.setVolume(Int(target.rounded()), for: player.playerId)
                        volume = nil
                    }
                }
                .accessibilityLabel("Volume")
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
    }

    private var bottomBar: some View {
        HStack {
            Button {
                model.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .foregroundStyle(model.currentQueue?.shuffleEnabled == true ? Theme.accent : .secondary)
            }
            .accessibilityLabel("Shuffle")
            .accessibilityValue(model.currentQueue?.shuffleEnabled == true ? Text("On") : Text("Off"))
            Spacer()
            Button {
                showsPicker = true
            } label: {
                Label(model.selectedPlayer?.name ?? "", systemImage: "hifispeaker")
                    .font(.subheadline)
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            Spacer()
            Button {
                showsQueue = true
            } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel("Queue")
            Spacer().frame(width: 20)
            Button {
                model.cycleRepeat()
            } label: {
                Image(systemName: model.currentQueue?.repeatMode == .one ? "repeat.1" : "repeat")
                    .foregroundStyle((model.currentQueue?.repeatMode ?? .off) == .off ? .secondary : Theme.accent)
            }
            .accessibilityLabel("Repeat")
        }
        .font(.title3)
        .buttonStyle(.plain)
    }
}
