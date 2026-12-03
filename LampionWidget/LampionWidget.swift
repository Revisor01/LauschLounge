import SwiftUI
import WidgetKit
import AppIntents
import LampionKit

/// Widgets and controls of Lampion.
@main
struct LampionWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        PlayPauseControl()
    }
}

/// One moment of the widget.
struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: NowPlayingSnapshot?
    let signedIn: Bool
}

/// Reads the shared state and refreshes it from the server when possible.
struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: .now, snapshot: .preview, signedIn: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(NowPlayingEntry(date: .now, snapshot: context.isPreview ? .preview : NowPlayingSnapshot.load(), signedIn: true))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        let completion = UncheckedCompletion(call: completion)
        Task {
            let store = AccountStore()
            let signedIn = store.account != nil
            var snapshot = NowPlayingSnapshot.load()
            if let fresh = await Self.refresh(snapshot, store: store) { snapshot = fresh }
            let entry = NowPlayingEntry(date: .now, snapshot: snapshot, signedIn: signedIn)
            let next = Date.now.addingTimeInterval(snapshot?.state == .playing ? 5 * 60 : 30 * 60)
            completion.call(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    /// WidgetKit calls the completion once from any thread, but does not mark it Sendable.
    private struct UncheckedCompletion: @unchecked Sendable {
        let call: (Timeline<NowPlayingEntry>) -> Void
    }

    /// Asks the server what the chosen speaker plays now.
    private static func refresh(_ old: NowPlayingSnapshot?, store: AccountStore) async -> NowPlayingSnapshot? {
        guard let old, let http = store.httpClient() else { return nil }
        let client = MAClient(sender: http)
        guard let players = try? await client.players(), let player = players.first(where: { $0.playerId == old.playerId }) else {
            return nil
        }
        let queue = try? await client.activeQueue(playerId: player.playerId)
        let item = queue?.currentItem
        var snapshot = NowPlayingSnapshot(
            playerId: player.playerId, queueId: player.queueId, playerName: player.name,
            title: item?.title ?? player.currentMedia?.title,
            subtitle: item?.subtitle ?? player.currentMedia?.artist,
            state: queue?.state ?? player.playbackState,
            elapsed: queue?.position() ?? 0,
            duration: item?.duration ?? player.currentMedia?.duration
        )
        if snapshot.title == old.title, snapshot.subtitle == old.subtitle {
            snapshot.artwork = old.artwork
        } else if let image = item?.artwork, let url = http.address.imageURL(for: image, size: 300) {
            var request = URLRequest(url: url, timeoutInterval: 8)
            if let token = http.token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            snapshot.artwork = try? await URLSession.shared.data(for: request).0
        }
        snapshot.save()
        return snapshot
    }
}

/// The current item with play and pause.
struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nowPlaying, provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("Shows what plays on your speaker and lets you pause or skip.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowPlayingEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, entry.signedIn {
                switch family {
                case .systemMedium: medium(snapshot)
                case .accessoryRectangular: rectangular(snapshot)
                default: small(snapshot)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "light.cylindrical.ceiling")
                        .font(.title2)
                        .foregroundStyle(Color("AccentColor"))
                    (entry.signedIn ? Text("Choose a speaker in Lampion.") : Text("Sign in to Lampion."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(for: .widget) {
            WidgetBackground(artwork: entry.snapshot?.artwork)
        }
        .widgetURL(URL(string: "lampion://now-playing"))
    }

    private func small(_ snapshot: NowPlayingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Artwork(data: snapshot.artwork)
                    .frame(width: 56, height: 56)
                Spacer()
                PlayPauseButton(isPlaying: snapshot.state == .playing)
            }
            Spacer(minLength: 6)
            Text(snapshot.title ?? String(localized: "Nothing is playing"))
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Text(snapshot.playerName)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func medium(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack(spacing: 14) {
            Artwork(data: snapshot.artwork)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.title ?? String(localized: "Nothing is playing"))
                    .font(.headline)
                    .lineLimit(2)
                if let subtitle = snapshot.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 18) {
                    Button(intent: PreviousTrackIntent()) {
                        Image(systemName: "backward.fill")
                    }
                    PlayPauseButton(isPlaying: snapshot.state == .playing)
                    Button(intent: NextTrackIntent()) {
                        Image(systemName: "forward.fill")
                    }
                    Spacer()
                    Label(snapshot.playerName, systemImage: "hifispeaker")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .font(.title3)
            }
        }
    }

    private func rectangular(_ snapshot: NowPlayingSnapshot) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(snapshot.title ?? String(localized: "Nothing is playing"))
                    .font(.headline)
                    .lineLimit(1)
                Text(snapshot.playerName)
                    .font(.caption)
                    .lineLimit(1)
            }
            Spacer()
            Button(intent: PlayPauseIntent()) {
                Image(systemName: snapshot.state == .playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.plain)
        }
    }
}

private struct PlayPauseButton: View {
    let isPlaying: Bool

    var body: some View {
        Button(intent: PlayPauseIntent()) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.title2)
                .frame(width: 40, height: 40)
                .background(Color("AccentColor").opacity(0.18), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
    }
}

private struct Artwork: View {
    let data: Data?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                    .overlay { Image(systemName: "music.note").foregroundStyle(.tertiary) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct WidgetBackground: View {
    let artwork: Data?

    var body: some View {
        ZStack {
            Color(.systemBackground)
            if let artwork, let image = UIImage(data: artwork) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 40)
                    .opacity(0.35)
            }
        }
    }
}

/// Play and pause from Control Center and the Lock Screen.
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.playPauseControl, provider: PlayPauseValueProvider()) { isPlaying in
            ControlWidgetToggle("Lampion", isOn: isPlaying, action: SetPlayingIntent()) { on in
                Label(on ? LocalizedStringKey("Playing") : LocalizedStringKey("Paused"), systemImage: on ? "pause.fill" : "play.fill")
            }
        }
        .displayName("Play or Pause")
        .description("Plays or pauses the speaker last chosen in Lampion.")
    }
}

struct PlayPauseValueProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        NowPlayingSnapshot.load()?.state == .playing
    }
}

extension NowPlayingSnapshot {
    static let preview = NowPlayingSnapshot(
        playerId: "preview", queueId: "preview", playerName: "Wohnzimmer",
        title: "Clair de Lune", subtitle: "Claude Debussy", state: .playing
    )
}
