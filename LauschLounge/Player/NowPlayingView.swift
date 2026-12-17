import SwiftUI
import LauschLoungeKit

/// Large artwork, position, transport and volume of what plays.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(SkipSetting.forwardKey, store: ActiveProfile.defaults) private var storedForward = 30
    @AppStorage(SkipSetting.backKey, store: ActiveProfile.defaults) private var storedBack = 15
    @AppStorage(PlaybackOption.chapterClockKey, store: ActiveProfile.defaults) private var chapterClock = false
    @AppStorage(PlaybackOption.voiceBoostKey, store: ActiveProfile.defaults) private var voiceBoost = false
    @AppStorage(PlaybackOption.trimSilenceKey, store: ActiveProfile.defaults) private var trimSilence = false
    @Environment(\.dismiss) private var dismiss
    @State private var glow = Theme.glow
    @State private var scrubbing: Double?
    @State private var volume: Double?
    @State private var showsQueue = false
    @State private var showsAssistant = false
    @State private var showsChapters = false
    @State private var showsInfo = false
    @State private var showsBookmarks = false
    @State private var transcript: TranscriptLink?
    @State private var showsLyrics = false
    @State private var waveform: [Float] = []
    /// Cover or, swiped to the left, the notes of the chapter playing.
    @State private var artworkPage = 0
    /// Words or transcript in the cover's place; a button opens them full size.
    @State private var pane: PlayerPane?

    enum PlayerPane: Equatable {
        case lyrics
        case transcript(TranscriptLink)
    }

    private var skipForward: Int { SkipSetting.forwardChoices.contains(storedForward) ? storedForward : 30 }
    private var skipBack: Int { SkipSetting.backChoices.contains(storedBack) ? storedBack : 15 }

    var body: some View {
        ZStack {
            LanternGlow(color: glow, fills: Appearance.shared.coverColoredPlayer)
            if let now = model.nowPlaying {
                content(now)
            } else {
                ContentUnavailableView("Nothing is playing", systemImage: "music.note", description: Text("Choose something in the library."))
            }
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showsQueue) { QueueEditorView() }
        .sheet(isPresented: $showsAssistant) {
            AssistantView()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsInfo) { MediaInfoSheet() }
        .sheet(item: $transcript) { TranscriptSheet(link: $0, episode: model.player.item, tint: glow) }
        .sheet(isPresented: $showsLyrics) {
            if let item = model.player.item {
                TranscriptSheet(title: "Lyrics", isLyrics: true, tint: glow, source: item.uri) { await model.lyrics(of: item) }
            }
        }
        .onChange(of: voiceBoost) { model.player.applyVoiceSettings() }
        .onChange(of: trimSilence) { model.player.applyVoiceSettings() }
        .sheet(isPresented: $showsBookmarks) {
            BookmarksSheet().presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showsChapters) {
            ChaptersSheet().presentationDetents([.medium, .large])
        }
        .onAppear { KeepAwake.shared.playerVisible = true }
        .onDisappear { KeepAwake.shared.playerVisible = false }
        .onChange(of: model.player.item?.uri) { pane = keptPane }
        .task(id: model.player.item?.uri) {
            waveform = []
            guard let item = model.player.item, item.mediaType == .track else { return }
            waveform = await model.waveformSamples(for: item, count: 120)
        }
    }

    private func content(_ now: NowPlaying) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            if let pane { paneCard(pane) } else { artwork(now) }

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(now.title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.player.item?.mediaType == .track {
                        Button { toggle(.lyrics) } label: {
                            Image(systemName: "quote.bubble").font(.title3)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(pane == .lyrics ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                        .accessibilityLabel("Lyrics")
                    }
                    if let link = transcriptLink {
                        Button { toggle(.transcript(link)) } label: {
                            Image(systemName: "text.quote").font(.title3)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(pane == .transcript(link) ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                        .accessibilityLabel("Transcript")
                    }
                    if !now.isLive {
                        Button { showsInfo = true } label: {
                            Image(systemName: "info.circle").font(.title3)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Media Info")
                    }
                }
                Text(verbatim: model.player.failure ?? now.subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(model.player.failure == nil ? 1 : 3)
                if now.isSpokenWord { chapterLine }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if now.isLive { liveBadge } else { progress(now) }
            transport(now)
            volumeRow
            toolbar(now)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 12)
    }

    private var transcriptLink: TranscriptLink? {
        model.player.item.flatMap(model.transcriptLink(of:))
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

    /// The current chapter, opening the chapter list, with the way to the one before and after.
    @ViewBuilder
    private var chapterLine: some View {
        if let chapter = model.currentChapter() {
            let chapters = model.currentChapters
            HStack(spacing: 2) {
            Button {
                showsChapters = true
            } label: {
                HStack(spacing: 8) {
                    Label(chapter.name, systemImage: "list.bullet.indent")
                        .lineLimit(1)
                    if let number = chapters.index(at: model.position), chapters.count > 1 {
                        Text("\(number + 1) of \(chapters.count)")
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                    }
                }
                .font(.subheadline.weight(.medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.accent)
            .accessibilityHint("Shows all chapters")
            .frame(maxWidth: .infinity, alignment: .leading)
            if chapters.count > 1 {
                chapterJump(chapters, forward: false)
                chapterJump(chapters, forward: true)
            }
            }
            .padding(.top, 4)
        }
    }

    private func chapterJump(_ chapters: [Chapter], forward: Bool) -> some View {
        let target = chapters.jump(from: model.position, forward: forward)
        return Button {
            if let target { model.seek(to: target) }
        } label: {
            Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(.subheadline)
                .frame(width: 36, height: 30)
                .tapArea(width: 36, height: 30)
        }
        .buttonStyle(.plain)
        .foregroundStyle(target == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.accent))
        .disabled(target == nil)
        .accessibilityLabel(forward ? Text("Next Chapter") : Text("Previous Chapter"))
    }

    private func toggle(_ shown: PlayerPane) {
        withAnimation(.smooth(duration: 0.3)) { pane = pane == shown ? nil : shown }
    }

    /// What stays open when the next item plays: its words, where it has them.
    private var keptPane: PlayerPane? {
        guard let item = model.player.item else { return nil }
        switch pane {
        case .lyrics: return item.mediaType == .track ? .lyrics : nil
        case .transcript: return transcriptLink.map(PlayerPane.transcript)
        case nil: return nil
        }
    }

    /// The pane in the cover's square, on the cover's color, with buttons to open it full size or close it.
    private func paneCard(_ pane: PlayerPane) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Group {
                            switch pane {
                            case .lyrics: Text("Lyrics")
                            case .transcript: Text("Transcript")
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        Spacer()
                        paneButton("arrow.up.left.and.arrow.down.right", "Open Full Size") {
                            switch pane {
                            case .lyrics: showsLyrics = true
                            case .transcript(let link): transcript = link
                            }
                        }
                        paneButton("xmark", "Show Cover") { toggle(pane) }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    switch pane {
                    case .lyrics:
                        if let item = model.player.item {
                            TranscriptSheet(title: "Lyrics", isLyrics: true, tint: glow, source: item.uri, inline: true) { await model.lyrics(of: item) }
                        }
                    case .transcript(let link):
                        TranscriptSheet(link: link, episode: model.player.item, tint: glow, inline: true)
                    }
                }
                .background {
                    LinearGradient(colors: [glow.darkened(by: 0.45), glow.darkened(by: 0.75)], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .environment(\.colorScheme, .dark)
            }
            .padding(.horizontal, 8)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func paneButton(_ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.12), in: Circle())
                .tapArea(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func progress(_ now: NowPlaying) -> some View {
        if let duration = now.duration, duration > 0 {
            // Music refreshes often enough for the waveform fill to glide; spoken word only needs the clock.
            TimelineView(.periodic(from: .now, by: now.isSpokenWord ? 0.5 : 0.1)) { context in
                let live = model.livePosition(at: context.date)
                let position = scrubbing ?? live
                VStack(spacing: 4) {
                    if now.isSpokenWord, chapterClock, let clock = ChapterClock.at(live, chapters: model.currentChapters, duration: duration) {
                        // The bar spans the chapter playing; positions are turned back into the book's.
                        let start = live - clock.elapsed
                        ChapterScrubber(
                            position: clock.elapsed, duration: clock.duration,
                            loaded: model.loadedPosition.map { $0 - start }, chapters: [],
                            scrubbing: Binding(get: { scrubbing.map { $0 - start } }, set: { scrubbing = $0.map { $0 + start } })
                        ) {
                            model.seek(to: $0 + start)
                        }
                    } else if now.isSpokenWord {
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
                    let clock = now.isSpokenWord && chapterClock ? ChapterClock.at(position, chapters: model.currentChapters, duration: duration) : nil
                    let shown = clock.map { ($0.elapsed, $0.duration) } ?? (position, duration)
                    HStack {
                        Text(formatDuration(shown.0))
                            .foregroundStyle(scrubbing == nil ? Color.secondary : Theme.accent)
                        Spacer()
                        if now.isSpokenWord {
                            // What is left of the whole item at the speed playing, the time it really takes.
                            Text("\(formatSpan(max(0, duration - position) / max(model.playbackSpeed, 0.1))) left")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(formatDuration(duration))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Text("-" + formatDuration(max(0, shown.1 - shown.0)))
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
                .background(playTint, in: Circle())
                .shadow(color: playTint.opacity(0.35), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isPlaying ? Text("Pause") : Text("Play"))
    }

    /// The cover's color, darkened so the white symbol stays readable, when the player takes it.
    private var playTint: Color {
        Appearance.shared.coverColoredPlayer ? glow.darkened(by: 0.35) : Theme.fill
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
            AirPlayButton()
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel("Speaker")
            toolbarButton("list.bullet", "Queue") { showsQueue = true }
                .frame(maxWidth: .infinity)
            if AssistantModel.offered, !model.profile.isChild, model.assistant.hasKey {
                toolbarButton("sparkles", "Claude") { showsAssistant = true }
                    .frame(maxWidth: .infinity)
            }
            if now.isSpokenWord {
                toolbarButton(model.bookmarks.of(model.player.item?.uri ?? "").isEmpty ? "bookmark" : "bookmark.fill", "Bookmarks") { showsBookmarks = true }
                    .frame(maxWidth: .infinity)
            }
            if let entry = model.player.entry, let origin = PlayingOrigin.of(entry.item, collection: entry.collection) {
                toolbarButton(origin.symbol, origin.title) { model.open(origin) }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private func toolbarButton(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var speedMenu: some View {
        Menu {
            Picker("Playback Speed", selection: Binding(get: { nearestSpeed }, set: { model.setPlaybackSpeed($0) })) {
                ForEach(AppModel.speedChoices, id: \.self) { speed in
                    Text(verbatim: speedLabel(speed)).tag(speed)
                }
            }
            if model.player.item?.mediaType == .audiobook {
                Toggle("Only This Book", isOn: Binding(get: { model.currentHasOwnSpeed }, set: { _ in model.toggleOwnSpeed() }))
            }
            if model.player.item?.mediaType == .podcastEpisode {
                Section {
                    Toggle("Voice Boost", systemImage: "waveform.badge.plus", isOn: $voiceBoost)
                    Toggle("Shorten Pauses", systemImage: "forward.frame", isOn: $trimSilence)
                }
            }
        } label: {
            // While a pause is shortened the label shows the rate it runs at, so the effect can be watched.
            let rate = model.isPlaying ? model.player.pauseRate : nil
            Text(verbatim: speedLabel(rate ?? model.playbackSpeed))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(model.playbackSpeed == 1 && !soundShaped ? Color.secondary : Theme.accent)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.2), value: rate)
                .scaleEffect(rate == nil ? 1 : 1.12)
                .frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .topTrailing) {
                    if soundShaped {
                        Image(systemName: rate == nil ? "waveform" : "forward.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .offset(x: 2, y: 6)
                    }
                }
        }
        .accessibilityLabel("Playback Speed")
        .accessibilityValue(Text(verbatim: speedLabel(model.playbackSpeed)))
    }

    /// A podcast plays with boosted voices or shortened pauses.
    private var soundShaped: Bool {
        model.player.item?.mediaType == .podcastEpisode && (voiceBoost || trimSilence)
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
                let chapters = model.currentChapters
                if !chapters.isEmpty {
                    Button("End of Chapter") { model.setSleepTimer(.endOfChapter) }
                    if let current = chapters.index(at: model.position), current + 1 < chapters.count {
                        Button("End of Next Chapter") { model.setSleepTimer(.endOfNextChapter) }
                        Menu("End of Chosen Chapter") {
                            ForEach(Array(chapters.indices.dropFirst(current)), id: \.self) { index in
                                Button {
                                    model.setSleepTimer(.endOfChapterAt(index))
                                } label: {
                                    Text(verbatim: chapters[index].name)
                                }
                            }
                        }
                    }
                }
                switch now.mediaType {
                case .audiobook: Button("End of Book") { model.setSleepTimer(.endOfItem) }
                case .podcastEpisode: Button("End of Episode") { model.setSleepTimer(.endOfItem) }
                case .radio: EmptyView()
                default: Button("End of Track") { model.setSleepTimer(.endOfItem) }
                }
            }
        } label: {
            // Running, the timer shows its minutes instead of the moon; the row keeps one height either way.
            Group {
                if let end {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Image(systemName: "moon.zzz").font(.title3)
                }
            }
            .foregroundStyle(end == nil ? Color.secondary : Theme.accent)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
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
        case .album: "Album"
        case .podcast: "Podcast"
        case .book: "Audiobook"
        }
    }
}

extension TranscriptLink: @retroactive Identifiable {
    public var id: URL { url }
}
