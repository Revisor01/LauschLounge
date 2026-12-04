import SwiftUI
import LampionKit

/// The player for what plays on this iPhone itself: downloads, and followed episodes streamed from their publisher.
struct OfflinePlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SkipSetting.backKey) private var storedBack = 15
    @AppStorage(SkipSetting.forwardKey) private var storedForward = 30
    @State private var scrubbing: Double?

    private var offline: OfflinePlayer { model.offline }
    private var back: Int { SkipSetting.backChoices.contains(storedBack) ? storedBack : 15 }
    private var forward: Int { SkipSetting.forwardChoices.contains(storedForward) ? storedForward : 30 }

    var body: some View {
        NavigationStack {
            if let record = offline.record {
                List {
                    Section {
                        header(record)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    if offline.queue.count > 1 {
                        Section("Up Next") {
                            ForEach(Array(offline.queue.enumerated()), id: \.element.id) { index, entry in
                                Button {
                                    offline.play(offline.queue, startingAt: index)
                                } label: {
                                    HStack {
                                        Text(entry.item.name)
                                            .foregroundStyle(index == offline.index ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                                            .lineLimit(1)
                                        Spacer()
                                        if index == offline.index {
                                            Image(systemName: "waveform")
                                                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: offline.isPlaying)
                                                .foregroundStyle(Theme.accent)
                                        } else {
                                            Text(formatDuration(entry.item.duration))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    let chapters = record.item.details.chapters
                    if !chapters.isEmpty {
                        Section("Chapters") {
                            ChapterRows(chapters: chapters, currentIndex: chapters.index(at: offline.position), duration: offline.duration) { chapter in
                                offline.seek(to: chapter.start)
                                offline.resume()
                            }
                        }
                    }
                }
                .listStyle(.plain)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        AirPlayButton()
                            .frame(width: 32, height: 32)
                            .accessibilityLabel("Speaker")
                    }
                    ToolbarItem(placement: .principal) {
                        Label(record.fileName.isEmpty ? LocalizedStringKey("On this iPhone") : LocalizedStringKey("Downloaded"), systemImage: record.fileName.isEmpty ? "iphone" : "arrow.down.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
            } else {
                ContentUnavailableView("Nothing plays", systemImage: "arrow.down.circle")
            }
        }
    }

    private func header(_ record: DownloadRecord) -> some View {
        VStack(spacing: 20) {
            ArtworkView(
                url: (record.item.thumb ?? record.podcast?.thumb).flatMap { model.imageURL(for: $0, size: 600) },
                fallbackURL: record.podcast?.thumb.flatMap { model.imageURL(for: $0, size: 600) },
                mediaType: record.item.mediaType, cornerRadius: 14
            )
            .frame(maxWidth: 300)
            .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
            VStack(spacing: 4) {
                if case let show = model.offlineSubtitle(record), !show.isEmpty {
                    Text(show)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
                Text(record.item.name)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            scrubber
            controls
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var scrubber: some View {
        let duration = max(offline.duration ?? 0, 1)
        let shown = scrubbing ?? offline.position
        return VStack(spacing: 4) {
            Slider(value: Binding(get: { min(shown, duration) }, set: { scrubbing = $0 }), in: 0...duration) { editing in
                if !editing, let target = scrubbing {
                    offline.seek(to: target)
                    scrubbing = nil
                }
            }
            .tint(Theme.accent)
            .accessibilityLabel("Position")
            HStack {
                Text(formatSpan(shown))
                Spacer()
                Text(verbatim: "−" + formatSpan(max(0, duration - shown)))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if offline.isMusic { musicControls } else { spokenControls }
    }

    private var musicControls: some View {
        HStack(spacing: 44) {
            Button { offline.previous() } label: {
                Image(systemName: "backward.fill").font(.title)
            }
            .accessibilityLabel("Previous")
            Button { offline.toggle() } label: {
                Image(systemName: offline.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(offline.isPlaying ? Text("Pause") : Text("Play"))
            Button { offline.next() } label: {
                Image(systemName: "forward.fill").font(.title)
            }
            .disabled(!offline.hasNext)
            .accessibilityLabel("Next")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .sensoryFeedback(.selection, trigger: offline.index)
    }

    private var spokenControls: some View {
        HStack(spacing: 36) {
            speedMenu
            Button { offline.skip(-back) } label: {
                Image(systemName: "gobackward.\(back)").font(.title)
            }
            .accessibilityLabel(Text("Back \(back) seconds"))
            Button { offline.toggle() } label: {
                Image(systemName: offline.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(offline.isPlaying ? Text("Pause") : Text("Play"))
            Button { offline.skip(forward) } label: {
                Image(systemName: "goforward.\(forward)").font(.title)
            }
            .accessibilityLabel(Text("Forward \(forward) seconds"))
            Color.clear.frame(width: 40, height: 1)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
    }

    private var speedMenu: some View {
        Menu {
            Picker("Playback Speed", selection: Binding(get: { offline.speed }, set: { offline.setSpeed($0) })) {
                ForEach(AppModel.speedChoices, id: \.self) { speed in
                    Text(verbatim: speed.formatted(.number.precision(.fractionLength(0...2))) + "×").tag(speed)
                }
            }
        } label: {
            Text(verbatim: offline.speed.formatted(.number.precision(.fractionLength(0...2))) + "×")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(offline.speed == 1 ? Color.secondary : Theme.accent)
                .frame(minWidth: 40, minHeight: 32, alignment: .leading)
        }
        .accessibilityLabel("Playback Speed")
    }
}
