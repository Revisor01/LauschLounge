import Foundation

extension ServerAddress {
    /// The server's authenticated door to its Sendspin server, on the same address as the API.
    public var sendspinURL: URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path += "/sendspin"
        return components.url!
    }
}

/// A live Sendspin connection: pumps a WebSocket through a `SendspinSession`.
public actor SendspinConnection {
    public enum Event: Sendable, Equatable {
        case session(SendspinSession.Event)
        /// Emitted once at the end, with the reason if it was not an orderly close.
        case closed(SendspinError?)
    }

    /// Without any message for this long the server counts as gone; the clock exchange alone talks every few seconds.
    static let silenceLimitMicros: Int64 = 20_000_000
    /// The handshake up to the first activation has to finish within this time.
    static let setupLimitMicros: Int64 = 15_000_000

    private let url: URL
    private let urlSession: URLSession
    private let audio: @Sendable (SendspinAudioChunk) -> Void
    private let stream: @Sendable (SendspinSession.Event) -> Void
    private var session: SendspinSession
    private var task: URLSessionWebSocketTask?
    private var ticker: Task<Void, Never>?
    private var finished = false
    private var activated = false
    private var started: Int64 = 0
    private var lastReceived: Int64 = 0
    private let continuation: AsyncStream<Event>.Continuation

    /// What happens on the connection, ending with `closed`.
    public nonisolated let events: AsyncStream<Event>

    /// `stream` sees every session event and `audio` every chunk, in order and off the main thread,
    /// so a buffer can be set up for a new stream before its first chunk arrives.
    public init(
        url: URL, session: SendspinSession, urlSession: URLSession = .shared,
        stream: @escaping @Sendable (SendspinSession.Event) -> Void = { _ in },
        audio: @escaping @Sendable (SendspinAudioChunk) -> Void
    ) {
        self.stream = stream
        self.url = url
        self.session = session
        self.urlSession = urlSession
        self.audio = audio
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(200))
    }

    /// Opens the socket and serves it until the connection ends.
    public func run() async {
        guard task == nil, !finished else { return }
        let task = urlSession.webSocketTask(with: url)
        task.maximumMessageSize = 1024 * 1024
        self.task = task
        task.resume()
        started = SendspinClock.now()
        lastReceived = started
        perform(session.start())
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                await self?.tick()
            }
        }
        while !finished {
            do {
                let message = try await task.receive()
                let received = SendspinClock.now()
                lastReceived = received
                switch message {
                case .string(let text): perform(session.receive(text: Data(text.utf8)))
                case .data(let data): perform(session.receive(binary: data, at: received))
                @unknown default: break
                }
            } catch {
                finish(.transport(error.localizedDescription))
            }
        }
    }

    /// Reports the device's volume and mute state to the server.
    public func setVolume(_ level: Int, muted: Bool) {
        perform(session.setVolume(level, muted: muted))
    }

    /// Tells the server whether the device can play right now.
    public func setAvailable(_ available: Bool) {
        perform(session.setAvailable(available))
    }

    /// Says goodbye and closes.
    public func disconnect(reason: String = "shutdown") {
        guard !finished else { return }
        perform(session.goodbye(reason: reason))
        finish(nil)
    }

    private func tick() {
        guard !finished else { return }
        let time = SendspinClock.now()
        if !activated, time - started > Self.setupLimitMicros { return finish(.timedOut) }
        if time - lastReceived > Self.silenceLimitMicros { return finish(.timedOut) }
        perform(session.tick())
    }

    private func perform(_ outputs: [SendspinSession.Output]) {
        for output in outputs {
            guard !finished else { return }
            switch output {
            case .sendText(let data):
                send(.string(String(decoding: data, as: UTF8.self)))
            case .sendBinary(let data):
                send(.data(data))
            case .audio(let chunk):
                audio(chunk)
            case .event(let event):
                if case .activated = event { activated = true }
                stream(event)
                continuation.yield(.session(event))
            case .close(let error):
                finish(error)
            }
        }
    }

    /// Sends in call order, which the encryption counters depend on.
    private func send(_ message: URLSessionWebSocketTask.Message) {
        task?.send(message) { [weak self] error in
            guard let error else { return }
            Task { await self?.finish(.transport(error.localizedDescription)) }
        }
    }

    private func finish(_ error: SendspinError?) {
        guard !finished else { return }
        finished = true
        ticker?.cancel()
        ticker = nil
        // An orderly goodbye is still in the send queue; the close frame follows it.
        task?.cancel(with: error == nil ? .normalClosure : .goingAway, reason: nil)
        task = nil
        continuation.yield(.closed(error))
        continuation.finish()
    }
}
