import SwiftUI
import LauschLoungeKit

/// One episode: play, progress, chapters, show notes and links.
struct EpisodeDetailView: View {
    @Environment(AppModel.self) private var model
    let episode: MediaItem
    let podcast: MediaItem
    @State private var full: MediaItem?
    @State private var notes: AttributedString?
    /// A transcript opened to read, whether or not the episode plays.
    @State private var reading: TranscriptLink?

    private var item: MediaItem { full ?? episode }

    var body: some View {
        let item = item
        let chapters = model.chapters(of: item)
        List {
            Section {
                header(item)
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if !chapters.isEmpty {
                Section("Chapters") {
                    ChapterRows(
                        chapters: chapters,
                        currentIndex: model.isCurrent(item) ? chapters.index(at: model.position) : nil,
                        duration: item.duration,
                        notes: model.chapterNotes(of: item, chapters: chapters)
                    ) { model.playChapter($0, of: item) }
                }
            }
            if let notes {
                Section("Show Notes") {
                    Text(notes)
                        .font(.callout)
                        .tint(Theme.accent)
                        .modifier(SelectableUnlessLocked())
                        .listRowSeparator(.hidden)
                }
            }
            let events = history.sorted { $0.date > $1.date }
            if !events.isEmpty {
                Section("History") {
                    ForEach(events) { event in
                        LabeledContent {
                            Text(event.date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                                .font(.caption.monospacedDigit())
                        } label: {
                            Label { event.text } icon: { Image(systemName: event.symbol).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            let links = model.isLocked ? [] : item.details.links.filter { $0.type != ItemLink.chapters }.compactMap { link in LinkPolicy.webPage(link.url).map { (link, $0) } }
            if !links.isEmpty {
                Section("Links") {
                    ForEach(links, id: \.1) { link, url in
                        Link(destination: url) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(linkTitle(link.type))
                                    Text(verbatim: url.host() ?? link.url)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "safari").foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(podcast.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis.circle") {
                    PlayedToggle(item: item)
                    Button("Play Next", systemImage: "text.insert") { model.play(item, option: .next) }
                    Button("Add to Queue", systemImage: "text.append") { model.play(item, option: .add) }
                    DownloadActions(item: item, podcast: podcast)
                }
            }
        }
        .task(id: item.uri) { await model.loadChapters(of: item) }
        .sheet(item: $reading) { TranscriptSheet(link: $0, episode: item) }
        .task(id: model.showNotes(of: item)) {
            notes = model.showNotes(of: item).map(ShowNotes.attributed)
        }
    }

    private func header(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ArtworkView(
                    url: (item.thumb ?? podcast.thumb).flatMap { model.imageURL(for: $0, size: 300) },
                    fallbackURL: podcast.thumb.flatMap { model.imageURL(for: $0, size: 300) },
                    mediaType: .podcastEpisode, cornerRadius: 8
                )
                .frame(width: 84, height: 84)
                .overlay { CoverStatus(item: item, cornerRadius: 8, showsSource: false) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(podcast.name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(5)
                    EpisodeFacts(episode: item)
                }
            }
            SpokenActionRow(item: item, podcast: podcast, showsTime: true)
            let heard = model.history.entry(for: item.uri)
            let bytes = model.downloads.record(for: item)?.bytes ?? item.details.bytes
            let chapterList = model.chapters(of: item)
            let chapters = chapterList.count
            let noted = model.chapterNotes(of: item, chapters: chapterList).compactMap { $0 }.count
            let transcript = model.transcriptLink(of: item)
            if heard != nil || item.trackNumber != nil || item.discNumber != nil || bytes != nil || chapters > 0 || transcript != nil {
                FactRow {
                    if let number = item.trackNumber { FactTile(label: "Episode", value: String(number)) }
                    if let season = item.discNumber { FactTile(label: "Season", value: String(season)) }
                    if let bytes, bytes > 0 { FactTile(label: "Size", value: formatBytes(bytes)) }
                    if chapters > 0 { FactTile(label: "Chapters", value: String(chapters)) }
                    if noted > 0 { FactTile(label: "Chapter Notes", value: String(noted)) }
                    if let transcript {
                        Button { reading = transcript } label: {
                            FactTile(label: "Transcript", value: String(localized: "Read"), link: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the transcript to read")
                    }
                    if let heard {
                        if heard.finishes > 0 { FactTile(label: "Heard", value: "\(heard.finishes)×") }
                        FactTile(label: "Last Played", value: heard.lastPlayed.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        if heard.plays > 1 { FactTile(label: "Started", value: "\(heard.plays)×") }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Published, downloaded, and what this iPhone recorded.
    private var history: [HistoryEvent] {
        var events: [HistoryEvent] = []
        if let released = item.released {
            events.append(HistoryEvent(date: released, symbol: "megaphone", text: Text("Published")))
        }
        if let record = model.downloads.record(for: item) {
            events.append(HistoryEvent(date: record.added, symbol: "arrow.down.circle", text: Text("Downloaded")))
        }
        return events + HistoryEvent.onThisPhone(model.ownHistoryEntry(for: item.uri))
    }

    private func linkTitle(_ type: String) -> LocalizedStringKey {
        switch type {
        case "website": "Website"
        default: "Link"
        }
    }
}
