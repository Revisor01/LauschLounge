import AVFoundation
import Observation
import LauschLoungeKit

/// Where an item's audio comes from: files on the iPhone or streams, with the headers the source wants.
/// A book can come in several files that play as one.
struct PlaybackSource: Sendable {
    struct Part: Sendable {
        var url: URL
        var headers: [String: String] = [:]
        /// Seconds from the start of the whole item.
        var start: Double = 0
    }

    var parts: [Part]

    init(url: URL, headers: [String: String] = [:]) {
        parts = [Part(url: url, headers: headers)]
    }

    init(parts: [Part]) {
        self.parts = parts
    }

    var url: URL { parts[0].url }
    var headers: [String: String] { parts[0].headers }
}

/// Plays everything on this iPhone: downloads, Plex and Audiobookshelf streams, podcast episodes and radio.
/// AirPlay carries the sound to other speakers.
@MainActor
@Observable
final class PhonePlayer {
    struct Entry: Identifiable, Hashable, Sendable {
        let item: MediaItem
        /// The album, playlist, show or station list it was started from, for its name and cover.
        let collection: MediaItem?

        var id: String { item.uri }

        init(_ item: MediaItem, collection: MediaItem? = nil) {
            self.item = item
            self.collection = collection
        }
    }

    enum Repeat: Sendable { case off, all, one }

    private(set) var entry: Entry?
    private(set) var isPlaying = false
    /// Set while the stream fills before sound comes.
    private(set) var isBuffering = false
    private(set) var position: Double = 0
    private(set) var duration: Double?
    private(set) var speed: Double = 1
    private(set) var queue: [Entry] = []
    private(set) var index = 0
    private(set) var shuffled = false
    private(set) var repeatMode: Repeat = .off
    private(set) var failure: String?
    /// Up to which moment the stream is already loaded; nil while nothing around the playing moment is.
    private(set) var buffered: Double?

    /// Finds the audio of an item; downloads come first, then the source's stream.
    @ObservationIgnored var resolve: ((MediaItem) async throws -> PlaybackSource)?
    /// Where an episode or book picks up; music and radio start from the top.
    @ObservationIgnored var resumeOf: ((MediaItem) -> Double)?
    /// Der gespeicherte Hörstand von Buch oder Folge; nil, wo keiner bekannt ist.
    @ObservationIgnored var knownResumeOf: ((MediaItem) -> Double?)?
    /// Gesetzt, bis eine zurückgelegte Reihe spielt: ihre Stelle kann älter sein als der Hörstand.
    @ObservationIgnored private var restored = false
    /// A speed of the item's own, such as a podcast's; nil plays at the general speed.
    @ObservationIgnored var speedOf: ((MediaItem) -> Double?)?
    /// Percent from which this item counts as heard.
    @ObservationIgnored var finishOf: ((MediaItem) -> Int)?
    /// The volume an entry plays at, below one to even out loudness.
    @ObservationIgnored var volumeOf: ((Entry) -> Float)?
    /// Seconds before the end where the item stops and the next begins.
    @ObservationIgnored var outroOf: ((MediaItem) -> Int?)?
    @ObservationIgnored private var skippedOutro = false
    /// The speed chosen for everything without one of its own.
    @ObservationIgnored private var generalSpeed: Double = 1
    var generalSpeedValue: Double { generalSpeed }
    /// Called with what was heard: the item, the second reached and whether it ended.
    @ObservationIgnored var onProgress: ((MediaItem, Int, Bool) -> Void)?
    /// Where to go on from after a pause of some length, or after an interruption; nil stays.
    @ObservationIgnored var rewindTarget: ((_ position: Double, _ pause: TimeInterval, _ interrupted: Bool) -> Double?)?
    /// Called each second while the clock runs, for what follows the position closely.
    @ObservationIgnored var onTick: (() -> Void)?
    @ObservationIgnored private var pauseMark = PauseMark()
    @ObservationIgnored private var resumeRule = InterruptionResume()
    /// The sleep timer's fade, as a share of the volume.
    @ObservationIgnored var fade: Float = 1 {
        didSet { applyVolume() }
    }
    /// Called when what the lock screen and widget show changes.
    @ObservationIgnored var onChange: (() -> Void)?

    // A queue player loads the next file of a book while the current one still plays.
    @ObservationIgnored private var player = AVQueuePlayer()
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var itemObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var sessionObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var recorder: PlaybackRecorder { .shared }
    @ObservationIgnored private var rangesObservation: NSKeyValueObservation?
    @ObservationIgnored private var lastReport: Double = -1
    /// Where the current entry was reported as heard, so it counts once and a later report does not undo it.
    @ObservationIgnored private var heardAt: Double?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var endCheck: Task<Void, Never>?
    @ObservationIgnored private var unshuffled: [Entry] = []
    @ObservationIgnored private var parts: [PlaybackSource.Part] = []
    @ObservationIgnored private var timeline = PartTimeline(starts: [0])
    @ObservationIgnored private var part = 0
    /// The following file of the item, already queued behind the current one.
    @ObservationIgnored private var upcoming: (index: Int, item: AVPlayerItem)?
    /// Die Datei, die zum Eintrag spielt; Ende und Fehler jeder anderen kommen zu spät und zählen nicht.
    @ObservationIgnored private var playing: ObjectIdentifier?
    /// Set while a file is swapped or a seek lands, so the old item's clock does not move the position.
    @ObservationIgnored private var settling = false

    /// The rest of the current track, ready in its own player for a crossfade.
    @ObservationIgnored private var tail: AVPlayer?
    @ObservationIgnored private var fadeBoundary: Any?
    /// The track fading out while the next one already plays.
    @ObservationIgnored private var fadingOut: AVPlayer?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    /// The incoming track's share of the volume during a crossfade.
    @ObservationIgnored private var crossIn: Float = 1

    /// How often a running episode or book reports its position, so a crash loses little.
    private static let reportEvery: Double = 15

    init() {
        wirePlayer()
        watchSession()
    }

    /// Eigene Funktion, weil nach einem Neustart der Medien-Dienste ein neuer Player dasselbe braucht.
    private func wirePlayer() {
        player.automaticallyWaitsToMinimizeStalling = true
        // Otherwise an Apple TV takes the stream over as external playback, and the iPhone no longer sets its volume; iOS 17 drops a HomePod without it.
        if #available(iOS 18, *) { player.allowsExternalPlayback = false }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.ticked(time.seconds) }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            let reason = player.reasonForWaitingToPlay
            Task { @MainActor in self?.statusChanged(status, waiting: reason) }
        }
    }

    /// Interruptions and route changes come from the system and stop playback without the app's doing.
    private func watchSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        sessionObservers = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let reason = (info[AVAudioSessionInterruptionReasonKey] as? UInt).flatMap(AVAudioSession.InterruptionReason.init)
                let resume = (info[AVAudioSessionInterruptionOptionKey] as? UInt).map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) }
                var detail = type == .began ? "began" : "ended"
                if let reason { detail += ", reason \(reason == .appWasSuspended ? "app suspended" : reason == .routeDisconnected ? "route disconnected" : reason == .builtInMicMuted ? "mic muted" : "default")" }
                if let resume { detail += resume ? ", may resume" : ", no resume" }
                MainActor.assumeIsolated {
                    self?.recorder.note(.interrupted, detail)
                    guard let self else { return }
                    if type == .began {
                        self.pauseMark.interruptionBegan()
                        self.resumeRule.began()
                        if self.isPlaying { self.resumeRule.pausedBySystem() }
                    } else if self.resumeRule.ended(mayResume: resume ?? false), !self.isPlaying, self.entry != nil {
                        self.recorder.note(.resumed, "after the interruption")
                        self.resume()
                    }
                }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
                let previous = (note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription)?
                    .outputs.map(\.portName).joined(separator: ", ") ?? "?"
                MainActor.assumeIsolated {
                    let why = reason.map(PlaybackRecorder.describe) ?? "?"
                    self?.recorder.note(.route, "\(why): \(previous) → \(PlaybackRecorder.route)")
                }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.servicesWereReset() }
            },
        ]
    }

    /// Nach einem Neustart der Medien-Dienste sind Player und Dateien verwaist und spielen nie wieder.
    private func servicesWereReset() {
        recorder.note(.failed, "media services were reset")
        let wasPlaying = isPlaying
        cutCrossfade()
        dropPreparedFade()
        unload()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        statusObservation = nil
        player = AVQueuePlayer()
        wirePlayer()
        applyVolume()
        guard let entry else { return }
        // Ohne Datei im neuen Player lädt auch die Wiedergabe-Taste das Stück an seiner Stelle neu.
        if wasPlaying { return load(entry, from: position) }
        isBuffering = false
        onChange?()
    }

    /// Errors and stalls of the playing file, which otherwise only show as silence.
    private func watch(_ item: AVPlayerItem) {
        let center = NotificationCenter.default
        let id = ObjectIdentifier(item)
        itemObservers.forEach(center.removeObserver)
        itemObservers = [
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] note in
                let cause = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                let error = cause.map(Self.describe) ?? "?"
                let message = cause?.localizedDescription
                let reset = cause.map(Self.isServicesReset) ?? false
                MainActor.assumeIsolated {
                    self?.recorder.note(.failed, "stopped before the end: \(error)")
                    self?.failed(id, message, servicesReset: reset)
                }
            },
            center.addObserver(forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.recorder.note(.stalled, "ran out of data at \(Int(self.position)) s, loaded to \(self.buffered.map { "\(Int($0)) s" } ?? "nothing")")
                    self.ranDry(id)
                }
            },
            center.addObserver(forName: AVPlayerItem.newErrorLogEntryNotification, object: item, queue: .main) { [weak self] note in
                let event = (note.object as? AVPlayerItem)?.errorLog()?.events.last
                let detail = event.map { "\($0.errorStatusCode) \($0.errorDomain) \($0.errorComment ?? "")" } ?? "?"
                MainActor.assumeIsolated { self?.recorder.note(.failed, "network: \(detail)") }
            },
        ]
        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let cause = item.error as NSError?
            let error = cause.map(Self.describe) ?? "?"
            let message = cause?.localizedDescription
            let reset = cause.map(Self.isServicesReset) ?? false
            Task { @MainActor in
                self?.recorder.note(.failed, "file could not open: \(error)")
                self?.failed(id, message, servicesReset: reset)
            }
        }
    }

    /// Manche Dateien sind kürzer als ihre angegebene Länge; der Player wartet dann am Ende für immer, statt es zu melden.
    private func ranDry(_ id: ObjectIdentifier) {
        let start = timeline.absolute(part: part, offset: 0)
        let end = part + 1 < parts.count ? timeline.starts[part + 1] : duration
        guard id == playing, !isLive, StreamEnd.isNear(position: position, start: start, end: end) else { return }
        let at = position
        endCheck?.cancel()
        endCheck = Task { [weak self] in
            try? await Task.sleep(for: StreamEnd.patience)
            guard let self, !Task.isCancelled, id == self.playing, self.isPlaying, abs(self.position - at) < 1,
                  self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else { return }
            self.recorder.note(.ended, "stream ran dry at \(Int(at)) s, taken as the end")
            self.player.pause()
            self.ended()
        }
    }

    private nonisolated static func isServicesReset(_ error: NSError) -> Bool {
        error.domain == AVFoundationErrorDomain && error.code == AVError.Code.mediaServicesWereReset.rawValue
    }

    /// Ohne Anzeige bliebe bei einer ausgefallenen Datei nur Stille unter laufender Wiedergabe.
    private func failed(_ id: ObjectIdentifier, _ message: String?, servicesReset: Bool) {
        // Nach einem Neustart der Medien-Dienste folgt deren eigene Meldung und lädt neu.
        guard id == playing, entry != nil, !servicesReset else { return }
        cutCrossfade()
        dropPreparedFade()
        report(finished: false)
        // Ohne Datei im Player öffnet die Wiedergabe-Taste das Stück neu.
        unload()
        failure = message ?? MediaError.unavailable.localizedDescription
        isBuffering = false
        isPlaying = false
        onChange?()
    }

    private nonisolated static func describe(_ error: NSError) -> String {
        let under = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { " (\($0.domain) \($0.code))" } ?? ""
        return "\(error.domain) \(error.code)\(under) \(error.localizedDescription)"
    }

    var isActive: Bool { entry != nil }
    /// A download is all there; a stream only as far as it has loaded.
    var loaded: Double? {
        guard !isLive else { return nil }
        if !parts.isEmpty, parts.allSatisfy(\.url.isFileURL) { return duration }
        return buffered
    }
    var item: MediaItem? { entry?.item }
    var isMusic: Bool { entry?.item.mediaType == .track }
    var isSpokenWord: Bool { entry.map { $0.item.mediaType == .audiobook || $0.item.mediaType == .podcastEpisode } ?? false }
    /// Voice boost and shortened pauses are made for talk shows, not for read books.
    var isPodcastEpisode: Bool { entry?.item.mediaType == .podcastEpisode }
    /// A radio stream has no end and no position to jump to.
    var isLive: Bool { entry?.item.mediaType == .radio }
    var hasNext: Bool { index + 1 < queue.count || (repeatMode == .all && !queue.isEmpty) }
    var hasPrevious: Bool { index > 0 }
    var upNext: ArraySlice<Entry> { queue.indices.contains(index + 1) ? queue[(index + 1)...] : [] }

    // MARK: Starting

    /// Plays entries in a row, starting with the one at `start`, from `seconds` or where it was left.
    func play(_ entries: [Entry], startingAt start: Int = 0, from seconds: Double? = nil, shuffle: Bool = false) {
        guard !entries.isEmpty else { return }
        cutCrossfade()
        if entries.count == 1, let current = entry, current.id == entries[0].id, seconds == nil {
            return resume()
        }
        unshuffled = entries
        if shuffle {
            var rest = entries
            let first = rest.remove(at: min(start, rest.count - 1))
            queue = [first] + rest.shuffled()
            index = 0
        } else {
            queue = entries
            index = min(max(start, 0), entries.count - 1)
        }
        shuffled = shuffle
        load(queue[index], from: seconds)
    }

    /// Puts entries right after the current one or at the end of the row.
    func enqueue(_ entries: [Entry], next: Bool) {
        guard !entries.isEmpty else { return }
        guard isActive, queue.indices.contains(index) else { return play(entries) }
        let current = queue[index]
        (queue, index) = QueueAdding.adding(entries, to: queue, current: index, next: next)
        let position = unshuffled.firstIndex { $0.id == current.id } ?? unshuffled.count
        unshuffled = QueueAdding.adding(entries, to: unshuffled, current: position, next: false).queue
        onChange?()
    }

    func remove(at offsets: IndexSet) {
        let current = queue[index]
        let removing = offsets.filter { $0 != index }
        queue = queue.enumerated().filter { !removing.contains($0.offset) }.map(\.element)
        index = queue.firstIndex(of: current) ?? 0
        onChange?()
    }

    func move(from source: IndexSet, to destination: Int) {
        let current = queue[index]
        queue.move(fromOffsets: source, toOffset: destination)
        index = queue.firstIndex(of: current) ?? 0
        onChange?()
    }

    func jump(to position: Int) {
        guard queue.indices.contains(position) else { return }
        cutCrossfade()
        index = position
        load(queue[index], from: nil)
    }

    func next() {
        guard !queue.isEmpty else { return }
        cutCrossfade()
        if index + 1 < queue.count {
            index += 1
        } else if repeatMode == .all {
            index = 0
        } else {
            return
        }
        load(queue[index], from: nil)
    }

    /// Back to the start, or to the one before when it has only just begun.
    func previous() {
        cutCrossfade()
        if position > 3 || !hasPrevious || isSpokenWord { return seek(to: 0) }
        index -= 1
        load(queue[index], from: nil)
    }

    func toggleShuffle() {
        guard let current = entry else { return }
        if shuffled {
            queue = unshuffled
            index = queue.firstIndex(of: current) ?? 0
        } else {
            let rest = queue.filter { $0 != current }.shuffled()
            queue = [current] + rest
            index = 0
        }
        shuffled.toggle()
        onChange?()
    }

    func cycleRepeat() {
        repeatMode = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        onChange?()
    }

    private func load(_ entry: Entry, from seconds: Double?) {
        report(finished: false)
        restored = false
        dropPreparedFade()
        heardAt = nil
        skippedOutro = false
        // Sonst ginge die neu gewählte Stelle nach einer langen Pause ein Stück zurück.
        pauseMark.jumped()
        loadTask?.cancel()
        // Das alte Stück liefe sonst unter dem neuen Titel weiter, bis die Quelle gefunden ist.
        unload()
        self.entry = entry
        speed = speedOf?(entry.item) ?? generalSpeed
        failure = nil
        let start = seconds ?? startPoint(of: entry.item)
        position = start
        duration = entry.item.duration
        lastReport = -1
        settling = true
        isBuffering = true
        isPlaying = true
        onChange?()
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                guard let resolve else { throw MediaError.unavailable }
                let source = try await resolve(entry.item)
                guard !Task.isCancelled, self.entry?.id == entry.id else { return }
                self.start(source, from: start)
            } catch is CancellationError {
            } catch {
                guard self.entry?.id == entry.id else { return }
                self.failure = error.localizedDescription
                self.isBuffering = false
                self.isPlaying = false
                self.onChange?()
            }
        }
    }

    private func startPoint(of item: MediaItem) -> Double {
        switch item.mediaType {
        case .audiobook, .podcastEpisode: resumeOf?(item) ?? 0
        default: 0
        }
    }

    private func start(_ source: PlaybackSource, from seconds: Double) {
        let origin = source.url.isFileURL ? "download" : "stream"
        recorder.note(.started, "\(entry?.item.name ?? "?"), \(source.parts.count) file(s), \(origin), at \(Int(seconds)) s, to \(PlaybackRecorder.route)")
        parts = source.parts
        timeline = PartTimeline(starts: source.parts.map(\.start))
        let (index, offset) = timeline.locate(seconds)
        open(part: index, at: offset)
        resume()
    }

    /// Puts one file of the item into the player, at a point within that file.
    private func open(part index: Int, at offset: Double) {
        let item = makeItem(part: index)
        attach(item, part: index)
        settling = true
        player.removeAllItems()
        applyVolume()
        player.replaceCurrentItem(with: item)
        queueNext()
        guard !isLive else { settling = false; return }
        // With several files the whole length comes from the source; one file knows its own best.
        if parts.count == 1, let asset = item.asset as? AVURLAsset {
            let id = entry?.id
            Task { [weak self] in
                if let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0, self?.entry?.id == id {
                    self?.duration = length
                }
            }
        }
        land(at: offset)
    }

    private func makeItem(part index: Int) -> AVPlayerItem {
        let source = parts[index]
        let asset = source.headers.isEmpty
            ? AVURLAsset(url: source.url)
            : AVURLAsset(url: source.url, options: ["AVURLAssetHTTPHeaderFieldsKey": source.headers])
        let item = AVPlayerItem(asset: asset)
        // Spoken word keeps its pitch when sped up.
        item.audioTimePitchAlgorithm = .timeDomain
        if isPodcastEpisode, !isLive { tapIfWanted(item) }
        return item
    }

    // MARK: Voice and pauses

    /// The taps of the items made, so a changed setting reaches the one playing.
    @ObservationIgnored private let taps = NSMapTable<AVPlayerItem, VoiceTap>.weakToStrongObjects()
    /// Whether a pause plays faster right now.
    @ObservationIgnored private var inPause = false
    /// The rate a pause runs at right now, for the player to show; nil while voices play.
    private(set) var pauseRate: Double?

    private var voiceSettings: VoiceTap.Settings {
        VoiceTap.Settings(boost: PlaybackOption.voiceBoost, trimSilence: PlaybackOption.trimSilence)
    }

    /// Only items that need it get a tap; without one the audio path stays as the system builds it.
    private func tapIfWanted(_ item: AVPlayerItem) {
        let settings = voiceSettings
        guard settings.boost || settings.trimSilence, taps.object(forKey: item) == nil else { return }
        let tap = VoiceTap { [weak self] silent in
            MainActor.assumeIsolated { self?.pauseChanged(silent) }
        }
        tap.update(settings)
        taps.setObject(tap, forKey: item)
        Task { await tap.attach(to: item) }
    }

    /// Takes changed voice settings over in the item playing.
    func applyVoiceSettings() {
        guard let item = player.currentItem, isPodcastEpisode, !isLive else { return }
        if let tap = taps.object(forKey: item) { tap.update(voiceSettings) } else { tapIfWanted(item) }
        if !PlaybackOption.trimSilence { pauseChanged(false) }
    }

    private func pauseChanged(_ silent: Bool) {
        guard silent != inPause else { return }
        inPause = silent
        guard isPlaying, !isLive, player.rate > 0 else {
            pauseRate = nil
            return
        }
        let rate = silent ? SilenceDetector.pauseRate(for: speed) : speed
        pauseRate = silent ? rate : nil
        player.rate = Float(rate)
    }

    /// Follows the item that now plays: its end, its buffer and its state.
    private func attach(_ item: AVPlayerItem, part index: Int) {
        part = index
        inPause = false
        pauseRate = nil
        let id = ObjectIdentifier(item)
        playing = id
        watch(item)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended(of: id) }
        }
        buffered = nil
        rangesObservation = item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] item, _ in
            let ranges = item.loadedTimeRanges.map(\.timeRangeValue).compactMap { range -> ClosedRange<Double>? in
                let start = range.start.seconds, end = range.end.seconds
                return start.isFinite && end.isFinite && end >= start ? start...end : nil
            }
            let now = item.currentTime().seconds
            Task { @MainActor in self?.rangesChanged(ranges, at: now, of: item) }
        }
    }

    /// Queues the following file, so it is loaded before the current one ends; without one the player stops at the end.
    private func queueNext() {
        if let upcoming, player.items().contains(upcoming.item) { player.remove(upcoming.item) }
        upcoming = nil
        if part + 1 < parts.count, let current = player.currentItem {
            let next = makeItem(part: part + 1)
            if player.canInsert(next, after: current) {
                player.insert(next, after: current)
                upcoming = (part + 1, next)
            }
        }
        player.actionAtItemEnd = upcoming == nil ? .pause : .advance
    }


    private func land(at offset: Double) {
        settling = true
        guard offset > 0 else { return player.seek(to: .zero) { [weak self] _ in Task { @MainActor in self?.settling = false } } }
        // Without tolerances, because the default may land well beside a chapter's start.
        player.seek(to: CMTime(seconds: offset, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.settling = false }
        }
    }

    // MARK: Control

    /// Takes a changed loudness setting over at once, not only from the next track.
    func applyVolume() {
        player.volume = (entry.map { volumeOf?($0) ?? 1 } ?? 1) * fade * crossIn
    }

    func resume() {
        guard entry != nil else { return }
        alignRestored()
        resumeRule.listenerActed()
        let (pause, wasInterrupted) = pauseMark.resumed(at: .now)
        var from = position
        if isSpokenWord, !isLive, let pause, let target = rewindTarget?(position, pause, wasInterrupted), target < position - 0.5 {
            recorder.note(.resumed, "stepped back \(Int(position - target)) s after \(Int(pause)) s\(wasInterrupted ? ", interrupted" : "")")
            from = target
        }
        if player.currentItem == nil, let entry { return load(entry, from: from) }
        if from != position { seek(to: from) }
        recorder.note(.resumed, "at \(Int(position)) s, rate \(isLive ? 1 : speed), volume \(player.volume), external \(player.allowsExternalPlayback), to \(PlaybackRecorder.route)")
        let session = AVAudioSession.sharedInstance()
        let mode: AVAudioSession.Mode = isSpokenWord ? .spokenAudio : .default
        // Set again only when it differs, so a new title does not reroute a running AirPlay stream.
        if session.category != .playback || session.mode != mode || session.routeSharingPolicy != .longFormAudio {
            recorder.note(.route, "session set to \(mode == .spokenAudio ? "spoken audio" : "default"), to \(PlaybackRecorder.route)")
            // Long-form routing lets AirPlay 2 speakers take the audio as a whole, like the Music and Podcasts apps.
            try? session.setCategory(.playback, mode: mode, policy: .longFormAudio)
        }
        try? session.setActive(true)
        player.playImmediately(atRate: Float(isLive ? 1 : speed))
        isPlaying = true
        onChange?()
    }

    func pause() {
        resumeRule.listenerActed()
        recorder.note(.paused, "in the app or by a remote command at \(Int(position)) s")
        cutCrossfade()
        pauseMark.paused(at: .now)
        player.pause()
        // A live stream would go on from its old buffer; without the item, resuming opens it afresh.
        if isLive { player.removeAllItems() }
        isPlaying = false
        report(finished: false)
        onChange?()
    }

    func toggle() {
        if isPlaying { pause() } else { resume() }
    }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        // Die Stelle ist jetzt gewählt, nicht mehr nur zurückgelegt.
        restored = false
        cutCrossfade()
        dropPreparedFade()
        // Sonst ginge die gewählte Stelle nach einer langen Pause ein Stück zurück.
        pauseMark.jumped()
        let target = max(0, min(seconds, (duration ?? .greatestFiniteMagnitude) - 1))
        position = target
        let (index, offset) = timeline.locate(target)
        if index != part, parts.indices.contains(index) {
            let wasPlaying = isPlaying
            open(part: index, at: offset)
            if wasPlaying { player.playImmediately(atRate: Float(speed)) }
        } else {
            land(at: offset)
        }
        report(finished: false)
        onChange?()
    }

    func skip(_ seconds: Int) {
        seek(to: position + Double(seconds))
    }

    func setSpeed(_ value: Double) {
        speed = value
        // A podcast with its own speed keeps the general one untouched.
        if entry.map({ speedOf?($0.item) == nil }) ?? true { generalSpeed = value }
        if isPlaying, !isLive { player.rate = Float(value) }
        onChange?()
    }

    /// Format, size and origin of what plays, read from the file and, for a stream, from the server.
    func facts() async -> MediaFacts? {
        guard parts.indices.contains(part), let item = player.currentItem else { return nil }
        let source = parts[part]
        var facts = MediaFacts(isDownload: parts.allSatisfy(\.url.isFileURL), container: MediaFacts.container(of: source.url))
        if let track = try? await item.asset.loadTracks(withMediaType: .audio).first {
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 { facts.bitrate = Int(rate) }
            if let format = try? await track.load(.formatDescriptions).first {
                facts.codec = MediaFacts.codecName(CMFormatDescriptionGetMediaSubType(format))
                if let basic = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    facts.channels = Int(basic.mChannelsPerFrame)
                    facts.sampleRate = basic.mSampleRate
                }
            }
        }
        if facts.isDownload {
            facts.bytes = parts.reduce(Int64(0)) { sum, part in
                sum + Int64((try? part.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        } else {
            // One byte is enough for the server to name the whole size and the type.
            var request = URLRequest(url: source.url, timeoutInterval: 10)
            for (field, value) in source.headers { request.setValue(value, forHTTPHeaderField: field) }
            request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            if let (_, response) = try? await URLSession.shared.data(for: request), let http = response as? HTTPURLResponse {
                if facts.container == nil, let type = http.value(forHTTPHeaderField: "Content-Type") { facts.container = MediaFacts.container(mime: type) }
                if parts.count == 1, let range = http.value(forHTTPHeaderField: "Content-Range"), let total = range.split(separator: "/").last.flatMap({ Int64($0) }) {
                    facts.bytes = total
                }
            }
        }
        return facts
    }

    /// The row as it stands, to be put back later.
    var snapshot: QueueSnapshot? {
        guard entry != nil, !queue.isEmpty else { return nil }
        return QueueSnapshot(items: queue.map(\.item), collections: queue.map(\.collection), index: index, position: position)
    }

    /// Puts a row back, paused; the audio loads on the first play.
    func restore(_ snapshot: QueueSnapshot) {
        guard entry == nil, let restored = snapshot.restorable else { return }
        let entries = zip(restored.items, restored.collections).map { Entry($0, collection: $1) }
        queue = entries
        unshuffled = entries
        index = restored.index
        entry = entries[restored.index]
        position = restored.position
        duration = entries[restored.index].item.duration
        speed = speedOf?(entries[restored.index].item) ?? generalSpeed
        isPlaying = false
        isBuffering = false
        failure = nil
        self.restored = true
        alignRestored()
        onChange?()
    }

    /// Der Hörstand kann sich seit dem Sichern der Reihe bewegt haben, hier oder auf einem anderen Gerät.
    func alignRestored() {
        guard restored, let entry else { return }
        position = QueueSnapshot.position(of: entry.item, kept: position) { knownResumeOf?($0) }
    }

    /// Ends playback, keeping where it stopped.
    func stop() {
        guard entry != nil else { return }
        loadTask?.cancel()
        cutCrossfade()
        dropPreparedFade()
        player.pause()
        report(finished: false)
        unload()
        entry = nil
        queue = []
        unshuffled = []
        index = 0
        isPlaying = false
        isBuffering = false
        onChange?()
    }

    /// Nimmt die Dateien aus dem Player, damit nichts mehr spielt, endet oder meldet, was zum alten Stand gehört.
    private func unload() {
        player.pause()
        player.removeAllItems()
        endCheck?.cancel()
        upcoming = nil
        playing = nil
        rangesObservation = nil
        buffered = nil
        parts = []
        timeline = PartTimeline(starts: [0])
        part = 0
    }

    /// The item was marked heard elsewhere: its position must not report it unheard again.
    func markedHeard(_ uri: String) {
        switch MarkedHeard.action(isCurrent: entry?.item.uri == uri, isPlaying: isPlaying) {
        case .ignore: return
        case .keepPlaying: heardAt = heardAt ?? position
        case .clear:
            heardAt = heardAt ?? position
            stop()
        }
    }

    // MARK: Events

    private func rangesChanged(_ ranges: [ClosedRange<Double>], at offset: Double, of item: AVPlayerItem) {
        guard item === player.currentItem, offset.isFinite else { return }
        buffered = timeline.loaded(part: part, offset: offset, ranges: ranges)
    }

    private func ticked(_ seconds: Double) {
        guard entry != nil, seconds.isFinite, !isLive, !settling else { return }
        position = timeline.absolute(part: part, offset: seconds)
        if !skippedOutro, parts.count == 1, let entry, let duration,
           PodcastSettings.reachesOutro(position: position, duration: duration, outro: outroOf?(entry.item)) {
            skippedOutro = true
            recorder.note(.ended, "outro skipped at \(Int(position)) s")
            player.pause()
            return ended()
        }
        if isPlaying, timeline.reportDue(part: part, offset: seconds, last: lastReport, every: Self.reportEvery) { report(finished: false) }
        if isPlaying { planCrossfade() }
        onTick?()
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus, waiting: AVPlayer.WaitingReason?) {
        guard entry != nil else { return }
        if status == .waitingToPlayAtSpecifiedRate, !isBuffering {
            recorder.note(.stalled, "waiting: \(PlaybackRecorder.describe(waiting)) at \(Int(position)) s")
        }
        isBuffering = status == .waitingToPlayAtSpecifiedRate
        // A call or another app pausing us shows here; the person's own pause has set the flag already.
        if isPlaying, status == .paused, player.currentItem != nil {
            recorder.note(.paused, "by the system at \(Int(position)) s, route \(PlaybackRecorder.route)")
            resumeRule.pausedBySystem()
            pauseMark.paused(at: .now)
            isPlaying = false
            report(finished: false)
        }
        // Switching to AirPlay pauses for a moment and plays on by itself; the app has to follow.
        if !isPlaying, status == .playing, player.timeControlStatus == .playing, player.currentItem != nil {
            recorder.note(.resumed, "by the system at \(Int(position)) s")
            isPlaying = true
        }
        onChange?()
    }

    /// Das Ende einer Datei, die inzwischen ersetzt wurde, würde das neue Stück als gehört melden.
    private func ended(of id: ObjectIdentifier) {
        guard id == playing else { return }
        ended()
    }

    private func ended() {
        recorder.note(.ended, "file \(part + 1) of \(parts.count) at \(Int(position)) s")
        if part + 1 < parts.count {
            // Eine vorgeladene Datei mit Fehler bliebe stumm; neu geöffnet bekommt sie einen zweiten Versuch.
            if let upcoming, upcoming.index == part + 1, upcoming.item.status != .failed {
                // The queue moves on by itself; the app only follows, so no gap while the next file loads.
                if player.currentItem !== upcoming.item { player.advanceToNextItem() }
                // Now playing, no longer upcoming: queueNext would otherwise take it out of the player.
                self.upcoming = nil
                settling = false
                attach(upcoming.item, part: upcoming.index)
                queueNext()
                if isPlaying, player.rate == 0 { player.playImmediately(atRate: Float(speed)) }
            } else {
                open(part: part + 1, at: 0)
                if isPlaying { player.playImmediately(atRate: Float(speed)) }
            }
            return
        }
        report(finished: true)
        if repeatMode == .one, let entry { return load(entry, from: 0) }
        if hasNext { return next() }
        if let entry, QueueEnd.clearsPlayer(after: entry.item.mediaType) {
            stop()
            // Mit aktiver Audiositzung kann der Sperrbildschirm den leeren Player weiter zeigen.
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        isPlaying = false
        if let duration { position = duration }
        onChange?()
    }

    // MARK: Crossfade

    /// A few seconds ahead, the rest of the track waits in a second player, landed where the fade begins.
    private func planCrossfade() {
        let seconds = Double(MusicSetting.crossfade)
        guard tail == nil, fadingOut == nil, parts.count == 1, repeatMode != .one, let entry, let following,
              let length = player.currentItem?.duration.seconds, length.isFinite,
              Crossfade.applies(seconds: seconds, current: entry.item, next: following.item, duration: length) else { return }
        let start = length - seconds
        guard position < start, start - position <= 6 else { return }
        let outgoing = AVPlayer(playerItem: makeItem(part: part))
        if #available(iOS 18, *) { outgoing.allowsExternalPlayback = false }
        outgoing.volume = 0
        let at = CMTime(seconds: start, preferredTimescale: 600)
        outgoing.seek(to: at, toleranceBefore: .zero, toleranceAfter: .zero)
        tail = outgoing
        fadeBoundary = player.addBoundaryTimeObserver(forTimes: [NSValue(time: at)], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.startCrossfade(over: seconds) }
        }
    }

    private var following: Entry? {
        if index + 1 < queue.count { return queue[index + 1] }
        return repeatMode == .all ? queue.first : nil
    }

    /// The second player carries the old track out while the queue moves on and the new one rises.
    private func startCrossfade(over seconds: Double) {
        guard let outgoing = tail, isPlaying else { return dropPreparedFade() }
        let base = (entry.map { volumeOf?($0) ?? 1 } ?? 1) * fade
        dropPreparedFade(keeping: outgoing)
        outgoing.volume = base
        outgoing.playImmediately(atRate: Float(speed))
        recorder.note(.ended, "crossfade over \(Int(seconds)) s at \(Int(position)) s")
        // The old track leaves the queue player, or its end would move the queue on a second time while the next one loads.
        player.pause()
        player.removeAllItems()
        upcoming = nil
        next()
        fadingOut = outgoing
        crossIn = 0
        applyVolume()
        let steps = max(Int(seconds * 20), 1)
        fadeTask = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { return }
                let volumes = Crossfade.volumes(progress: Double(step) / Double(steps))
                outgoing.volume = base * volumes.out
                self.crossIn = volumes.in
                self.applyVolume()
            }
            self?.cutCrossfade()
        }
    }

    /// Ends a running fade at once: the old track stops, the new one plays at full volume.
    private func cutCrossfade() {
        fadeTask?.cancel()
        fadeTask = nil
        fadingOut?.pause()
        fadingOut?.replaceCurrentItem(with: nil)
        fadingOut = nil
        if crossIn != 1 {
            crossIn = 1
            applyVolume()
        }
    }

    private func dropPreparedFade(keeping kept: AVPlayer? = nil) {
        if let fadeBoundary { player.removeTimeObserver(fadeBoundary) }
        fadeBoundary = nil
        if let tail, tail !== kept { tail.replaceCurrentItem(with: nil) }
        tail = nil
    }

    private func report(finished: Bool) {
        // Musik und Radio haben keinen Hörstand; eine zurückgelegte Reihe hat noch nichts gehört.
        guard let entry, isSpokenWord, !restored else { return }
        lastReport = position
        let early = !finished && FinishRule.isFinished(
            position: position, duration: duration ?? 0, at: finishOf?(entry.item) ?? FinishSetting.percent(for: entry.item.mediaType)
        )
        if finished || early {
            guard heardAt == nil else { return }
            heardAt = position
            return onProgress?(entry.item, Int(position.rounded()), true) ?? ()
        }
        // Only a jump back before that point makes it unheard again.
        if let heardAt, position >= heardAt - 1 { return }
        heardAt = nil
        onProgress?(entry.item, Int(position.rounded()), false)
    }
}

enum MediaError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        String(localized: "This item cannot be played right now.")
    }
}
