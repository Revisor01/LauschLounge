import SwiftUI
import LampionKit

/// Large artwork, position, transport and volume of the chosen speaker.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SkipSetting.forwardKey) private var storedForward = 30
    @AppStorage(SkipSetting.backKey) private var storedBack = 15
    @Environment(\.dismiss) private var dismiss
    @State private var glow = Theme.glow
    @State private var scrubbing: Double?
    @State private var volume: Double?
    @State private var showsQueue = false
    @State private var showsPicker = false
    @State private var showsChapters = false
    @State private var waveform: [Float] = []

    private var skipForward: Int { SkipSetting.forwardChoices.contains(storedForward) ? storedForward : 30 }
    private var skipBack: Int { SkipSetting.backChoices.contains(storedBack) ? storedBack : 15 }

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
        .sheet(isPresented: $showsQueue) { QueueEditorView() }
        .sheet(isPresented: $showsPicker) {
            PlayerPickerView().presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsChapters) {
            ChaptersSheet().presentationDetents([.medium, .large])
        }
        .task(id: model.currentSpokenMedia?.uri) { await model.loadSpokenItem() }
        .task(id: model.currentQueue?.currentItem?.mediaItem?.uri) {
            waveform = []
            guard let item = model.currentQueue?.currentItem?.mediaItem, model.currentSpokenMedia == nil else { return }
            waveform = await model.waveformSamples(for: item, count: 120)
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
                if now.isSpokenWord { chapterLine }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            progress(now)
            transport(now)
            volumeRow
            if now.isSpokenWord { spokenBar } else { bottomBar }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }

    /// The current chapter; opens the chapter list.
    @ViewBuilder
    private var chapterLine: some View {
        if let chapter = model.currentChapter() {
            Button {
                showsChapters = true
            } label: {
                Label(chapter.name, systemImage: "list.bullet.indent")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
            .padding(.top, 4)
            .accessibilityHint("Shows all chapters")
        }
    }

    @ViewBuilder
    private func progress(_ now: NowPlaying) -> some View {
        if let duration = now.duration, duration > 0 {
            // Music refreshes often enough for the waveform fill to glide; spoken word only needs the clock.
            TimelineView(.periodic(from: .now, by: now.isSpokenWord ? 0.5 : 0.1)) { context in
                let live = model.currentQueue?.position(at: context.date) ?? 0
                let position = scrubbing ?? live
                VStack(spacing: 4) {
                    if now.isSpokenWord {
                        let chapters = model.currentChapters
                        // Names the chapter under the finger while scrubbing.
                        Text(verbatim: scrubbing.flatMap { chapters.current(at: $0)?.name } ?? " ")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                        ChapterScrubber(position: live, duration: duration, chapters: chapters, scrubbing: $scrubbing) {
                            model.seek(to: $0)
                        }
                    } else if waveform.isEmpty {
                        // Outside sources carry no item to draw a waveform for; a plain bar still seeks.
                        ChapterScrubber(position: live, duration: duration, chapters: [], scrubbing: $scrubbing) {
                            model.seek(to: $0)
                        }
                    } else {
                        WaveformProgress(samples: waveform, position: live, duration: duration, scrubbing: $scrubbing) {
                            model.seek(to: $0)
                        }
                    }
                    HStack {
                        Text(formatDuration(position))
                            .foregroundStyle(scrubbing == nil ? Color.secondary : Theme.accent)
                        Spacer()
                        Text(formatDuration(duration))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Text("-" + formatDuration(max(0, duration - position)))
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption.monospacedDigit())
                }
            }
        }
    }

    private func transport(_ now: NowPlaying) -> some View {
        HStack {
            Spacer()
            if now.isSpokenWord {
                transportButton("gobackward.\(skipBack)", label: "Back \(skipBack) seconds") { model.skip(seconds: -skipBack) }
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
                transportButton("goforward.\(skipForward)", label: "Forward \(skipForward) seconds") { model.skip(seconds: skipForward) }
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
        if let player = model.selectedPlayer, let level = model.volumeLevel(of: player) {
            HStack(spacing: 12) {
                Image(systemName: player.followers.isEmpty ? "speaker.fill" : "hifispeaker.2.fill").foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }),
                    in: 0...100
                ) { editing in
                    if !editing, let target = volume {
                        model.setPlayingVolume(Int(target.rounded()))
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

    /// Speed, sleep timer and chapters take the place of shuffle and repeat for spoken word.
    private var spokenBar: some View {
        HStack {
            speedMenu
            Spacer()
            sleepMenu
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
                showsChapters = true
            } label: {
                Image(systemName: "list.bullet.indent")
            }
            .disabled(model.currentChapters.isEmpty)
            .accessibilityLabel("Chapters")
            Spacer().frame(width: 20)
            Button {
                showsQueue = true
            } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel("Queue")
        }
        .font(.title3)
        .buttonStyle(.plain)
    }

    private var speedMenu: some View {
        Menu {
            Picker("Playback Speed", selection: Binding(get: { nearestSpeed }, set: { model.setPlaybackSpeed($0) })) {
                ForEach(AppModel.speedChoices, id: \.self) { speed in
                    Text(verbatim: speedLabel(speed)).tag(speed)
                }
            }
        } label: {
            Text(verbatim: speedLabel(model.playbackSpeed))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(model.playbackSpeed == 1 ? Color.secondary : Theme.accent)
                .frame(minWidth: 40, minHeight: 32, alignment: .leading)
        }
        .accessibilityLabel("Playback Speed")
        .accessibilityValue(Text(verbatim: speedLabel(model.playbackSpeed)))
    }

    private var nearestSpeed: Double {
        AppModel.speedChoices.min { abs($0 - model.playbackSpeed) < abs($1 - model.playbackSpeed) } ?? 1
    }

    private func speedLabel(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }

    private var sleepMenu: some View {
        let end = model.sleepTimerEnd
        return Menu {
            if end != nil {
                Button("Turn Off Sleep Timer", systemImage: "moon.zzz", role: .destructive) { model.setSleepTimer(nil) }
            }
            Section("Sleep Timer") {
                ForEach(SleepTimerGoal.minuteChoices, id: \.self) { minutes in
                    Button {
                        model.setSleepTimer(.minutes(minutes))
                    } label: {
                        Text("\(minutes) minutes")
                    }
                }
                if !model.currentChapters.isEmpty {
                    Button("End of Chapter") { model.setSleepTimer(.endOfChapter) }
                }
                if model.nowPlaying?.mediaType == .audiobook {
                    Button("End of Book") { model.setSleepTimer(.endOfItem) }
                } else {
                    Button("End of Episode") { model.setSleepTimer(.endOfItem) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: end == nil ? "moon.zzz" : "moon.zzz.fill")
                if let end {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .font(.footnote.monospacedDigit())
                }
            }
            .foregroundStyle(end == nil ? Color.secondary : Theme.accent)
            .frame(minHeight: 32)
        }
        .accessibilityLabel("Sleep Timer")
        .accessibilityValue(end == nil ? Text("Off") : Text("On"))
    }
}
