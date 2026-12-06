import SwiftUI
import LampionKit

/// Large artwork, position, transport and volume of what plays.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SkipSetting.forwardKey, store: ActiveProfile.defaults) private var storedForward = 30
    @AppStorage(SkipSetting.backKey, store: ActiveProfile.defaults) private var storedBack = 15
    @Environment(\.dismiss) private var dismiss
    @State private var glow = Theme.glow
    @State private var scrubbing: Double?
    @State private var volume: Double?
    @State private var showsQueue = false
    @State private var showsChapters = false
    @State private var origin: PlayingOrigin?
    @State private var waveform: [Float] = []
    /// Cover or, swiped to the left, the notes of the chapter playing.
    @State private var artworkPage = 0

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
        .sheet(isPresented: Binding { origin != nil } set: { if !$0 { origin = nil } }) {
            if let origin { OriginSheet(origin: origin) }
        }
        .sheet(isPresented: $showsChapters) {
            ChaptersSheet().presentationDetents([.medium, .large])
        }
        .task(id: model.player.item?.uri) {
            waveform = []
            guard let item = model.player.item, item.mediaType == .track else { return }
            waveform = await model.waveformSamples(for: item, count: 120)
        }
    }

    private func content(_ now: NowPlaying) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            artwork(now)

            HStack(alignment: .top, spacing: 12) {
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
                originButton
            }

            if now.isLive { liveBadge } else { progress(now) }
            transport(now)
            volumeRow
            toolbar(now)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }

    /// The cover; where the chapter playing has notes of its own, they lie one swipe to the left and follow the chapters.
    @ViewBuilder
    private func artwork(_ now: NowPlaying) -> some View {
        let cover = ArtworkView(url: now.artwork, mediaType: now.mediaType, cornerRadius: 14) { glow = $0 }
            .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
            .scaleEffect(model.isPlaying ? 1 : 0.9)
            .animation(.spring(duration: 0.45, bounce: 0.2), value: model.isPlaying)
        if now.isSpokenWord, let notes = model.currentChapterNotes {
            // The square keeps the cover's size; the pager reaches to the screen's edges, so the shadow is not cut off.
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .padding(.horizontal, 8)
                .overlay {
                    TabView(selection: $artworkPage) {
                        cover
                            .padding(.horizontal, 36)
                            .padding(.vertical, 48)
                            .tag(0)
                        ChapterNotesCard(chapter: notes.chapter, html: notes.html)
                            .padding(.horizontal, 36)
                            .padding(.vertical, 48)
                            .tag(1)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .padding(.horizontal, -36)
                    .padding(.vertical, -48)
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: 7) {
                        ForEach(0..<2, id: \.self) { page in
                            Circle()
                                .fill(page == artworkPage ? Theme.accent : Color.secondary.opacity(0.35))
                                .frame(width: 7, height: 7)
                        }
                    }
                    .offset(y: 17)
                    .accessibilityHidden(true)
                }
        } else {
            cover.padding(.horizontal, 8)
        }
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
                let live = model.livePosition(at: context.date)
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
                        ChapterScrubber(position: live, duration: duration, loaded: model.loadedPosition, chapters: chapters, scrubbing: $scrubbing) {
                            model.seek(to: $0)
                        }
                    } else if waveform.isEmpty {
                        // Outside sources carry no item to draw a waveform for; a plain bar still seeks.
                        ChapterScrubber(position: live, duration: duration, loaded: model.loadedPosition, chapters: [], scrubbing: $scrubbing) {
                            model.seek(to: $0)
                        }
                    } else {
                        WaveformProgress(samples: waveform, position: live, duration: duration, loaded: model.loadedPosition, scrubbing: $scrubbing) {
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

    /// Play in the middle, skipping beside it, the playing mode at the edges: shuffle and repeat for music, speed and chapters for spoken word.
    private func transport(_ now: NowPlaying) -> some View {
        HStack(spacing: 0) {
            if now.isLive {
                Spacer()
                playButton(now)
                Spacer()
            } else {
                Group {
                    if now.isSpokenWord { speedMenu } else { shuffleButton }
                }
                .frame(maxWidth: .infinity)
                Group {
                    if now.isSpokenWord {
                        transportButton("gobackward.\(skipBack)", label: "Back \(skipBack) seconds") { model.skip(seconds: -skipBack) }
                    } else {
                        transportButton("backward.fill", label: "Previous") { model.transport(.previous) }
                    }
                }
                .frame(maxWidth: .infinity)
                playButton(now)
                Group {
                    if now.isSpokenWord {
                        transportButton("goforward.\(skipForward)", label: "Forward \(skipForward) seconds") { model.skip(seconds: skipForward) }
                    } else {
                        transportButton("forward.fill", label: "Next") { model.transport(.next) }
                    }
                }
                .frame(maxWidth: .infinity)
                Group {
                    if now.isSpokenWord { chaptersButton } else { repeatButton }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The one filled shape on the screen, in the accent color.
    private func playButton(_ now: NowPlaying) -> some View {
        Button {
            model.transport(.playPause)
        } label: {
            Image(systemName: model.isPlaying ? (now.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 76, height: 76)
                .background(Theme.accent, in: Circle())
                .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
    }

    private var shuffleButton: some View {
        Button {
            model.toggleShuffle()
        } label: {
            Image(systemName: "shuffle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(model.isShuffled ? Theme.accent : .secondary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Shuffle")
        .accessibilityValue(model.isShuffled ? Text("On") : Text("Off"))
    }

    private var repeatButton: some View {
        let mode = model.repeatState
        return Button {
            model.cycleRepeat()
        } label: {
            Image(systemName: mode == .one ? "repeat.1" : "repeat")
                .font(.title3.weight(.semibold))
                .foregroundStyle(mode == .off || mode == .unknown ? .secondary : Theme.accent)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Repeat")
        .accessibilityValue(mode == .one ? Text("One") : mode == .all ? Text("All") : Text("Off"))
    }

    private var chaptersButton: some View {
        Button {
            showsChapters = true
        } label: {
            Image(systemName: "list.bullet.indent")
                .font(.title3.weight(.semibold))
                .foregroundStyle(model.currentChapters.isEmpty ? .tertiary : .secondary)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(model.currentChapters.isEmpty)
        .accessibilityLabel("Chapters")
    }

    private func transportButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title.weight(.medium))
                .frame(width: 56, height: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The volume of where it plays: the iPhone, an AirPlay speaker or headphones.
    private var volumeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            SystemVolumeSlider()
                .frame(height: 34)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
        .font(.footnote)
    }

    private var liveBadge: some View {
        HStack(spacing: 6) {
            Circle().fill(.red).frame(width: 8, height: 8)
            Text("Live")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
            Spacer()
        }
        .foregroundStyle(.secondary)
    }

    /// Timer, speaker and queue the same for everything, in equal places on one quiet surface.
    private func toolbar(_ now: NowPlaying) -> some View {
        HStack(spacing: 0) {
            sleepMenu(now).frame(maxWidth: .infinity)
            AirPlayButton(title: "Speaker")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Speaker")
            toolbarButton("list.bullet", "Queue") { showsQueue = true }
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    /// A small round button to the album, show or book of what plays.
    @ViewBuilder
    private var originButton: some View {
        if let entry = model.player.entry, let target = PlayingOrigin.of(entry.item, collection: entry.collection) {
            Button { origin = target } label: {
                Image(systemName: target.symbol)
                    .font(.footnote.weight(.semibold))
                    .frame(width: 32, height: 32)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .accessibilityLabel(target.title)
        }
    }

    private func toolbarButton(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title3).frame(height: 26)
                Text(title).font(.caption2)
            }
            .foregroundStyle(.secondary)
        }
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
                .frame(minWidth: 44, minHeight: 44)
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

    private func sleepMenu(_ now: NowPlaying) -> some View {
        let end = model.sleepTimerEnd
        return Menu {
            if model.sleepGoal != nil {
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
                switch now.mediaType {
                case .audiobook: Button("End of Book") { model.setSleepTimer(.endOfItem) }
                case .podcastEpisode: Button("End of Episode") { model.setSleepTimer(.endOfItem) }
                case .radio: EmptyView()
                default: Button("End of Track") { model.setSleepTimer(.endOfItem) }
                }
            }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: end == nil ? "moon.zzz" : "moon.zzz.fill").font(.title3).frame(height: 26)
                if let end {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .font(.caption2.monospacedDigit())
                } else {
                    Text("Timer").font(.caption2)
                }
            }
            .foregroundStyle(end == nil ? Color.secondary : Theme.accent)
        }
        .accessibilityLabel("Sleep Timer")
        .accessibilityValue(end == nil ? Text("Off") : Text("On"))
    }
}

private extension PlayingOrigin {
    var symbol: String {
        switch self {
        case .album: "square.stack"
        case .podcast: "mic"
        case .book: "book.closed"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .album: "Go to Album"
        case .podcast: "Go to Podcast"
        case .book: "Go to Audiobook"
        }
    }
}

/// The page of what plays, over the player, so closing it leads back to the player.
private struct OriginSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let origin: PlayingOrigin

    var body: some View {
        NavigationStack {
            page
                .navigationDestination(for: MediaItem.self) { CollectionView(item: $0) }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch origin {
        case .album(let album): AlbumDetailView(item: album)
        case .book(let book): AudiobookDetailView(item: book)
        case .podcast:
            if let episode = model.player.entry?.item {
                PodcastDetailView(podcast: model.feeds.podcast(of: episode))
            }
        }
    }
}
