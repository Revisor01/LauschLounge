import SwiftUI
import LauschLoungeKit

/// An episode's transcript or a song's words; the line being heard stands out and stays in view, a tap jumps there.
struct TranscriptSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: LocalizedStringKey
    /// Song words are short lines, read at a glance.
    var isLyrics = false
    /// The cover's color, so the words lie on the same light as the player.
    var tint: Color = Theme.glow
    let source: String
    /// The episode, whose inserted ads move the transcript's times.
    var episode: MediaItem?
    /// Inside the player instead of a sheet: no header, smaller words, the player's own background.
    var inline = false
    let load: () async throws -> Transcript?
    @State private var transcript: Transcript?
    @State private var failed = false
    /// Scrolling by hand stops the following until the listener asks for it again.
    @State private var follows = true

    var body: some View {
        VStack(spacing: 0) {
            if !inline { header }
            Group {
                if let transcript {
                    if transcript.cues.isEmpty {
                        ContentUnavailableView(isLyrics ? "No Words" : "Empty Transcript", systemImage: "text.quote")
                    } else {
                        lines(transcript.shifted(episode.map(model.transcriptShifts(of:)) ?? []))
                    }
                } else if failed {
                    if isLyrics {
                        ContentUnavailableView("No Lyrics Found", systemImage: "music.note")
                    } else {
                        ContentUnavailableView {
                            Label("Could not load", systemImage: "exclamationmark.triangle")
                        } actions: {
                            Button("Try Again") { Task { await fetch() } }
                        }
                    }
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            if !inline {
                LinearGradient(colors: [tint.darkened(by: 0.45), tint.darkened(by: 0.75), .black], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
        }
        .environment(\.colorScheme, .dark)
        .presentationDragIndicator(.visible)
        .task(id: source) { await fetch() }
    }

    private func fetch() async {
        transcript = nil
        failed = false
        do {
            if let found = try await load() { transcript = found } else { failed = true }
        } catch {
            failed = true
        }
    }

    /// Follows the player only for what plays; another episode's transcript is just read.
    private var playsAlong: Bool { episode.map { model.isCurrent($0) } ?? true }

    /// What plays, small, with the way out beside it.
    private var header: some View {
        HStack(spacing: 12) {
            if !playsAlong, let episode {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: episode.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(title)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if let now = model.nowPlaying {
                ArtworkView(url: now.artwork, mediaType: now.mediaType, cornerRadius: 6)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: now.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: now.subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                Text(title).font(.headline)
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.12), in: Circle())
                    .tapArea(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 8)
    }

    private func lines(_ transcript: Transcript) -> some View {
        ScrollViewReader { proxy in
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let timed = transcript.isTimed && playsAlong
                let current = timed ? transcript.cue(at: model.livePosition(at: context.date)) : nil
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: isLyrics ? 26 : 18) {
                        ForEach(transcript.cues) { cue in
                            line(cue, current: current, timed: timed)
                                .id(cue.id)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 40)
                }
                .scrollIndicators(.hidden)
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                           .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in follows = false })
                .onChange(of: current?.id) { _, id in
                    guard follows, let id else { return }
                    withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.35)) }
                }
                .onAppear {
                    if let id = current?.id { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.35)) }
                }
                .overlay(alignment: .bottom) {
                    if timed, !follows {
                        Button {
                            follows = true
                            if let id = current?.id {
                                withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.35)) }
                            }
                        } label: {
                            Label("Follow Playback", systemImage: "text.line.first.and.arrowtriangle.forward")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: follows)
            }
        }
    }

    /// The line heard is bright, the others step back; the whole width answers a tap.
    private func line(_ cue: Transcript.Cue, current: Transcript.Cue?, timed: Bool) -> some View {
        let isCurrent = cue == current
        return Button {
            guard let start = cue.start else { return }
            model.seek(to: start)
            follows = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                if let speaker = cue.shownSpeaker {
                    Text(verbatim: speaker)
                        .font(.caption.weight(.semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(.white.opacity(0.5))
                }
                Text(verbatim: cue.text)
                    .font(isLyrics ? .system(size: inline ? 22 : 30, weight: .bold) : .system(inline ? .body : .title3, weight: .semibold))
                    .foregroundStyle(.white.opacity(!timed || isCurrent ? 1 : 0.32))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .scaleEffect(isCurrent ? 1.03 : 1, anchor: .leading)
            .animation(.spring(duration: 0.4), value: isCurrent)
        }
        .buttonStyle(.plain)
        .disabled(cue.start == nil || !timed)
    }
}

extension TranscriptSheet {
    /// An episode's transcript from the address its feed gives.
    init(link: TranscriptLink, episode: MediaItem?, tint: Color = Theme.glow, inline: Bool = false) {
        self.init(title: "Transcript", tint: tint, source: link.url.absoluteString, episode: episode, inline: inline) {
            let (data, response) = try await URLSession.shared.data(from: link.url)
            guard ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { throw URLError(.badServerResponse) }
            return Transcript.parse(data, type: link.type)
        }
    }
}
