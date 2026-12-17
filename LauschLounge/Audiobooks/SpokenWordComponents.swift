import SwiftUI
import LauschLoungeKit

/// A span such as "3h 12m", for durations and time left.
func formatSpan(_ seconds: Double) -> String {
    let whole = max(60, Int(seconds.rounded()))
    return Duration.seconds(whole).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}

/// Unplayed, started or finished at a glance.
struct ProgressRing: View {
    let state: ListeningState
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            switch state {
            case .unplayed:
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
            case .inProgress(let fraction):
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle()
                    .trim(from: 0, to: max(0.03, fraction))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            case .finished:
                Image(systemName: "checkmark.circle.fill")
                    .resizable()
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: Text {
        switch state {
        case .unplayed: Text("Unplayed")
        case .inProgress(let fraction): Text("\(Int((fraction * 100).rounded())) percent played")
        case .finished: Text("Played")
        }
    }
}

/// Chapters with the current one marked; a tap jumps there.
struct ChapterRows: View {
    let chapters: [Chapter]
    let currentIndex: Int?
    let duration: Double?
    /// Extra height per row where the rows stand outside a list, such as in a card.
    var rowPadding: CGFloat = 0
    /// Show notes for each chapter, where the episode's notes keep a part under its title.
    var notes: [String?] = []
    let onSelect: (Chapter) -> Void
    @Environment(\.linksLocked) private var linksLocked

    var body: some View {
        ForEach(Array(chapters.enumerated()), id: \.offset) { index, chapter in
            Button {
                onSelect(chapter)
            } label: {
                HStack(spacing: 12) {
                    Group {
                        if index == currentIndex {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent)
                        } else {
                            Text(verbatim: "\(index + 1)").foregroundStyle(.tertiary)
                        }
                    }
                    .font(.footnote.monospacedDigit())
                    .frame(width: 26)
                    if let picture = chapter.image.flatMap(URL.init(string:)) {
                        ArtworkView(url: picture, mediaType: .podcastEpisode, cornerRadius: 4)
                            .frame(width: 36, height: 36)
                    }
                    Text(chapter.name.isEmpty ? String(localized: "Chapter \(index + 1)") : chapter.name)
                        .fontWeight(index == currentIndex ? .semibold : .regular)
                        .foregroundStyle(index == currentIndex ? Theme.accent : .primary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    if notes.indices.contains(index), let html = notes[index] {
                        ChapterNotesButton(title: chapter.name, html: html)
                    }
                    if !linksLocked, let link = chapter.url.flatMap(LinkPolicy.webPage) {
                        Link(destination: link) {
                            Image(systemName: "link")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Open Chapter Link"))
                    }
                    Text(length(of: index))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, rowPadding)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(index == currentIndex ? .isSelected : [])
        }
    }

    private func length(of index: Int) -> String {
        guard let end = chapters.end(of: index, duration: duration) else { return formatDuration(chapters[index].start) }
        return formatDuration(end - chapters[index].start)
    }
}

/// A chapter's own show notes as a card the size of the cover, in the player.
struct ChapterNotesCard: View {
    let chapter: Chapter
    let html: String
    @State private var text: AttributedString?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: chapter.name)
                    .font(.headline)
                if let text {
                    Text(text)
                        .font(.callout)
                        .tint(Theme.accent)
                        .modifier(SelectableUnlessLocked())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
        }
        .id(chapter.position)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        // Read once per chapter; the player redraws every second.
        .task(id: html) { text = ShowNotes.attributed(html) }
    }
}

/// Selectable text, except in a locked child's profile, where the selection menu offers a web search.
struct SelectableUnlessLocked: ViewModifier {
    @Environment(\.linksLocked) private var locked

    func body(content: Content) -> some View {
        if locked {
            content
        } else {
            content.textSelection(.enabled)
        }
    }
}

/// Opens a chapter's own show notes with their links.
struct ChapterNotesButton: View {
    let title: String
    let html: String
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "doc.text")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28)
                .tapArea(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Show Notes"))
        .sheet(isPresented: $showing) {
            NavigationStack {
                ScrollView {
                    Text(ShowNotes.attributed(html))
                        .font(.callout)
                        .tint(Theme.accent)
                        .modifier(SelectableUnlessLocked())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(Text(verbatim: title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showing = false } }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

/// The chapters of what plays now, as a sheet from the player.
struct ChaptersSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ChapterRows(
                        chapters: model.currentChapters,
                        currentIndex: model.currentChapters.index(at: model.position),
                        duration: model.nowPlaying?.duration,
                        notes: model.player.item.map { model.chapterNotes(of: $0, chapters: model.currentChapters) } ?? []
                    ) { chapter in
                        model.seek(to: chapter.start)
                        dismiss()
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    if let index = model.currentChapters.index(at: model.position) {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Description or show notes, cut short until asked for.
struct ExpandableNotes: View {
    let text: AttributedString
    var collapsedLines = 5
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.callout)
                .lineLimit(expanded ? nil : collapsedLines)
                .tint(Theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            if text.characters.count > 220 {
                Button(expanded ? "Show Less" : "Show More") {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
                .font(.callout.weight(.medium))
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
        }
    }
}

/// Mark as played or unplayed, for menus and swipe actions.
struct PlayedToggle: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var finishedWording = false

    var body: some View {
        // Spelled out, so each title is its own translated text.
        if model.listeningState(of: item).isFinished {
            if finishedWording {
                Button("Mark as Unfinished", systemImage: "circle") { model.setPlayed(false, for: item) }
            } else {
                Button("Mark as Unplayed", systemImage: "circle") { model.setPlayed(false, for: item) }
            }
        } else {
            if finishedWording {
                Button("Mark as Finished", systemImage: "checkmark.circle") { model.setPlayed(true, for: item) }
            } else {
                Button("Mark as Played", systemImage: "checkmark.circle") { model.setPlayed(true, for: item) }
            }
        }
    }
}

/// Play, resume or pause for one audiobook or episode.
struct SpokenPlayButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    /// Adds the time left or the length, where nothing else on the screen shows it.
    var showsTime = false

    var body: some View {
        let current = model.isCurrent(item)
        Button {
            if current { model.transport(.playPause) } else { model.play(item) }
        } label: {
            // A plain stack, because a list row drops the icon of a Label; the time goes below so the word never breaks.
            HStack(spacing: 10) {
                Image(systemName: current && model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.headline)
                VStack(alignment: .leading, spacing: 0) {
                    Group {
                        if current && model.isPlaying {
                            Text("Pause")
                        } else if model.listeningState(of: item).isInProgress {
                            Text("Resume")
                        } else {
                            Text("Play")
                        }
                    }
                    .font(.headline)
                    if showsTime, !(current && model.isPlaying), let time = shownTime {
                        Text(verbatim: formatSpan(time))
                            .font(.caption.weight(.medium))
                            .opacity(0.85)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.fill)
        .controlSize(.large)
    }

    /// Time left once started, otherwise the whole length.
    private var shownTime: Double? {
        if model.listeningState(of: item).isInProgress { return model.remainingSeconds(of: item) }
        return item.duration.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// Play with two small buttons beside it: load onto the iPhone, and the listening state to change.
struct SpokenActionRow: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let podcast: MediaItem?
    var showsTime = false
    var finishedWording = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                SpokenPlayButton(item: item, showsTime: showsTime)
                DownloadIconButton(item: item, podcast: podcast)
                StateButton(item: item, finishedWording: finishedWording)
            }
            if let failure = model.downloads.failures[item.uri] {
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// A square button beside the play button, the size of its height.
struct SideButton<Label: View>: View {
    @ViewBuilder var label: Label

    var body: some View {
        label
            .font(.title3)
            .frame(width: 52, height: 52)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Load, the share loaded while it runs, or loaded with a menu to remove it.
struct DownloadIconButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    let podcast: MediaItem?

    var body: some View {
        let downloads = model.downloads
        if let share = downloads.progress[item.uri] {
            Button { downloads.cancel(item) } label: {
                SideButton {
                    ZStack {
                        Circle().stroke(Theme.accent.opacity(0.25), lineWidth: 3)
                        Circle().trim(from: 0, to: share).stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: "stop.fill").font(.caption2).foregroundStyle(Theme.accent)
                    }
                    .frame(width: 24, height: 24)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Cancel Download"))
            .accessibilityValue(Text(share.formatted(.percent.precision(.fractionLength(0)))))
        } else if let record = downloads.record(for: item) {
            Menu {
                Text("Downloaded · \(record.bytes.formatted(.byteCount(style: .file)))")
                Button("Remove Download", systemImage: "trash", role: .destructive) { downloads.remove(item) }
            } label: {
                SideButton { Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent) }
            }
            .accessibilityLabel(Text("Downloaded"))
        } else if model.canDownload(item) {
            Button { model.download(item, collection: podcast) } label: {
                SideButton {
                    Image(systemName: downloads.failures[item.uri] == nil ? "arrow.down.circle" : "exclamationmark.arrow.circlepath")
                        .foregroundStyle(downloads.failures[item.uri] == nil ? Theme.accent : .red)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Download"))
        }
    }
}

/// The listening state as a symbol; tapping offers to change it.
struct StateButton: View {
    @Environment(AppModel.self) private var model
    let item: MediaItem
    var finishedWording = false

    var body: some View {
        let state = model.listeningState(of: item)
        // Both choices always, so a started item can be reset as well as finished.
        Menu {
            if finishedWording {
                Button("Mark as Finished", systemImage: "checkmark.circle") { model.setPlayed(true, for: item) }
                    .disabled(state.isFinished)
                Button("Mark as Unfinished", systemImage: "arrow.counterclockwise") { model.setPlayed(false, for: item) }
                    .disabled(!state.isFinished && !state.isInProgress)
            } else {
                Button("Mark as Played", systemImage: "checkmark.circle") { model.setPlayed(true, for: item) }
                    .disabled(state.isFinished)
                Button("Mark as Unplayed", systemImage: "arrow.counterclockwise") { model.setPlayed(false, for: item) }
                    .disabled(!state.isFinished && !state.isInProgress)
            }
        } label: {
            SideButton { ProgressRing(state: state, size: 24) }
        }
        .accessibilityLabel(Text("Listening State"))
        .accessibilityValue(state.isFinished ? Text("Heard") : state.isInProgress ? Text("Started") : Text("New"))
    }
}

