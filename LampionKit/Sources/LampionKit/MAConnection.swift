import Foundation

/// Something that runs Music Assistant commands; the WebSocket connection and the HTTP client both do.
public protocol CommandSending: Sendable {
    /// Runs a command and returns its result.
    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue
}

/// An event pushed by the server.
public struct MAEvent: Sendable, Equatable {
    public let name: String
    public let objectId: String?
    public let data: JSONValue

    public init(name: String, objectId: String?, data: JSONValue) {
        self.name = name
        self.objectId = objectId
        self.data = data
    }
}

/// Splits incoming messages into results, errors, events and server info.
public enum IncomingMessage: Sendable, Equatable {
    case result(id: String, value: JSONValue, partial: Bool)
    case error(id: String, code: Int, details: String)
    case event(MAEvent)
    case serverInfo(ServerInfo)
    case other

    /// Parses one text frame in the order the server's own client uses.
    public static func parse(_ data: Data) -> IncomingMessage {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return .other }
        if let event = value["event"]?.stringValue {
            return .event(MAEvent(name: event, objectId: value["object_id"]?.stringValue, data: value["data"] ?? .null))
        }
        let id: String? = switch value["message_id"] {
        case .string(let text): text
        case .number(let number): String(Int(number))
        default: nil
        }
        if let id, let code = value["error_code"] {
            let number = if case .number(let n) = code { Int(n) } else { 0 }
            return .error(id: id, code: number, details: value["details"]?.stringValue ?? "")
        }
        if let id, let result = value["result"] {
            let partial = value["partial"] == .bool(true)
            return .result(id: id, value: result, partial: partial)
        }
        if value["server_id"] != nil, let info = try? value.decode(ServerInfo.self) {
            return .serverInfo(info)
        }
        return .other
    }
}

/// A live WebSocket connection to a Music Assistant server.
public actor MAConnection: CommandSending {
    private let address: ServerAddress
    private let token: String
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<JSONValue, Error>] = [:]
    private var partials: [String: [JSONValue]] = [:]
    private var infoContinuation: CheckedContinuation<ServerInfo, Error>?
    private var nextId = 1
    private let eventContinuation: AsyncStream<MAEvent>.Continuation
    private let closedContinuation: AsyncStream<Error?>.Continuation

    /// Events pushed by the server while connected.
    public nonisolated let events: AsyncStream<MAEvent>
    /// Emits once when the connection ends, with the reason if it failed.
    public nonisolated let closed: AsyncStream<Error?>

    /// The server's info, known after `connect()`.
    public private(set) var serverInfo: ServerInfo?

    public init(address: ServerAddress, token: String, session: URLSession = .shared) {
        self.address = address
        self.token = token
        self.session = session
        (events, eventContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(500))
        (closed, closedContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    /// Opens the socket, reads the server info and signs in with the token.
    @discardableResult
    public func connect(locale: String? = Locale.current.language.languageCode?.identifier) async throws -> ServerInfo {
        let task = session.webSocketTask(with: address.webSocketURL)
        task.maximumMessageSize = 64 * 1024 * 1024
        self.task = task
        task.resume()
        receiveTask = Task { [weak self] in await self?.receiveLoop() }

        let info: ServerInfo = try await withCheckedThrowingContinuation { continuation in
            setInfoContinuation(continuation)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                await self?.failInfo(MAError.timedOut)
            }
        }
        serverInfo = info
        guard info.isSupported else {
            close(with: MAError.unsupportedServer(schema: info.schemaVersion))
            throw MAError.unsupportedServer(schema: info.schemaVersion)
        }
        if info.onboardDone == false {
            close(with: MAError.setupRequired)
            throw MAError.setupRequired
        }
        var args: [String: JSONValue] = ["token": .string(token)]
        if info.schemaVersion >= 33, let locale { args["locale"] = .string(locale) }
        let result: JSONValue
        do {
            result = try await send("auth", args)
        } catch {
            close(with: MAError.authenticationFailed)
            throw MAError.authenticationFailed
        }
        guard result.isTruthy else {
            close(with: MAError.authenticationFailed)
            throw MAError.authenticationFailed
        }
        return info
    }

    /// Closes the connection.
    public func disconnect() {
        close(with: nil)
    }

    public func send(_ command: String, _ args: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard let task else { throw MAError.notConnected }
        let id = String(nextId)
        nextId += 1
        var message: [String: JSONValue] = ["message_id": .string(id), "command": .string(command)]
        if !args.isEmpty { message["args"] = .object(args) }
        let data = try JSONEncoder().encode(JSONValue.object(message))
        let text = String(decoding: data, as: UTF8.self)
        return try await withCheckedThrowingContinuation { continuation in
            register(id: id, continuation: continuation, text: text, task: task)
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                await self?.fail(id: id, error: MAError.timedOut)
            }
        }
    }

    private func register(id: String, continuation: CheckedContinuation<JSONValue, Error>, text: String, task: URLSessionWebSocketTask) {
        pending[id] = continuation
        task.send(.string(text)) { error in
            guard let error else { return }
            Task { await self.fail(id: id, error: MAError.transport(error.localizedDescription)) }
        }
    }

    private func setInfoContinuation(_ continuation: CheckedContinuation<ServerInfo, Error>) {
        if let serverInfo {
            continuation.resume(returning: serverInfo)
        } else {
            infoContinuation = continuation
        }
    }

    private func failInfo(_ error: Error) {
        infoContinuation?.resume(throwing: error)
        infoContinuation = nil
    }

    private func fail(id: String, error: Error) {
        pending.removeValue(forKey: id)?.resume(throwing: error)
    }

    private func receiveLoop() async {
        while let task {
            do {
                let message = try await task.receive()
                let data: Data = switch message {
                case .string(let text): Data(text.utf8)
                case .data(let data): data
                @unknown default: Data()
                }
                handle(IncomingMessage.parse(data))
            } catch {
                close(with: MAError.transport(error.localizedDescription))
                return
            }
        }
    }

    private func handle(_ message: IncomingMessage) {
        switch message {
        case .serverInfo(let info):
            serverInfo = info
            infoContinuation?.resume(returning: info)
            infoContinuation = nil
        case .event(let event):
            eventContinuation.yield(event)
        case .error(let id, let code, let details):
            partials.removeValue(forKey: id)
            pending.removeValue(forKey: id)?.resume(throwing: MAError.server(code: code, details: details))
        case .result(let id, let value, let partial):
            if partial {
                if case .array(let items) = value { partials[id, default: []].append(contentsOf: items) }
                return
            }
            var result = value
            if let earlier = partials.removeValue(forKey: id), case .array(let items) = value {
                result = .array(earlier + items)
            }
            pending.removeValue(forKey: id)?.resume(returning: result)
        case .other:
            break
        }
    }

    private func close(with error: Error?) {
        guard task != nil else { return }
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        receiveTask?.cancel()
        receiveTask = nil
        let failure = error ?? MAError.notConnected
        for continuation in pending.values { continuation.resume(throwing: failure) }
        pending.removeAll()
        partials.removeAll()
        infoContinuation?.resume(throwing: failure)
        infoContinuation = nil
        eventContinuation.finish()
        closedContinuation.yield(error)
        closedContinuation.finish()
    }
}
