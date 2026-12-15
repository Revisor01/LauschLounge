import Foundation

/// Sends a request body to the Claude Messages API.
public protocol ClaudeTransport: Sendable {
    func post(_ body: Data, headers: [String: String]) async throws -> (Data, Int)
}

/// The Messages API over HTTPS with the person's own key.
public struct ClaudeHTTPTransport: ClaudeTransport {
    public static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func post(_ body: Data, headers: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        // A turn with several tool calls can take a while.
        request.timeoutInterval = 120
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

/// Runs the tools Claude asks for.
public protocol AssistantToolHandler: Sendable {
    /// The tools as the API describes them.
    var definitions: [JSONValue] { get }
    /// Runs one tool; the text goes back to Claude.
    func run(_ name: String, input: JSONValue) async -> AssistantToolResult
}

public struct AssistantToolResult: Sendable, Equatable {
    public let text: String
    public let isError: Bool

    public init(_ text: String, isError: Bool = false) {
        self.text = text
        self.isError = isError
    }
}

/// The models a person can choose for the assistant.
public enum ClaudeModel: String, CaseIterable, Sendable, Identifiable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"

    public static let key = "claude.model"
    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .opus: "Claude Opus 5.5"
        case .sonnet: "Claude Sonnet 5.5"
        case .haiku: "Claude Haiku 5.5"
        }
    }

    /// Haiku has no model to hand a declined request to.
    var fallsBack: Bool { self != .haiku }

    public init(stored: String?) {
        self = stored.flatMap(ClaudeModel.init(rawValue:)) ?? .haiku
    }
}

/// Whether a profile agreed that its wishes, the time, what plays and matching titles of its library go to Anthropic.
public enum ClaudeConsent {
    public static let key = "claude.consent"
    /// Raised when what is sent changes, so every profile is asked again.
    public static let version = 1

    public static func isGiven(in defaults: UserDefaults) -> Bool {
        defaults.integer(forKey: key) >= version
    }

    public static func give(in defaults: UserDefaults) {
        defaults.set(version, forKey: key)
    }
}

public enum ClaudeError: Error, Equatable, LocalizedError {
    case missingKey
    case invalidKey
    case busy
    case refused
    case tooManySteps
    case server(Int, String)
    case unexpectedResponse

    public var errorDescription: String? {
        switch self {
        case .missingKey: String(localized: "Add your Claude API key in Settings first.", bundle: .module)
        case .invalidKey: String(localized: "Claude does not accept this API key.", bundle: .module)
        case .busy: String(localized: "Claude is busy right now. Try again in a moment.", bundle: .module)
        case .refused: String(localized: "Claude declined this request.", bundle: .module)
        case .tooManySteps: String(localized: "Claude needed too many steps and stopped.", bundle: .module)
        case .server(let code, let message): "Claude \(code): \(message)"
        case .unexpectedResponse: String(localized: "Claude sent an answer the app cannot read.", bundle: .module)
        }
    }
}

/// A conversation with Claude that searches the library and plays on this device.
public actor ClaudeAssistant {
    public static let apiVersion = "2026-10-21"
    /// Turns a declined request over to another model instead of ending it.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"
    static let maxSteps = 12

    private let transport: ClaudeTransport
    private let key: String
    private let model: ClaudeModel
    private let tools: AssistantToolHandler
    /// The conversation as the API saw it; answers go back unchanged, thinking blocks included.
    public private(set) var messages: [JSONValue] = []

    public init(key: String, model: ClaudeModel = .haiku, tools: AssistantToolHandler, transport: ClaudeTransport = ClaudeHTTPTransport()) {
        self.key = key
        self.model = model
        self.tools = tools
        self.transport = transport
    }

    static let system = """
    You are the listening assistant inside an iPhone app that plays the person's own music, audiobooks and podcasts. \
    Use the tools to find things, and play only IDs a tool returned in this conversation. \
    When a request is unclear, pick the most likely meaning and act; ask only when nothing fits. \
    Do what the person asks and add nothing unasked: a music playlist holds only music. \
    For music you are the DJ. Start by learning what the person owns for the wish: library_overview for the moods and genres, \
    then artists_by_mood for the artists who carry that feeling. From those artists and what you know as a DJ \
    (tempo, key, energy, era, which songs work together and which follow well) choose a starter and plan the set. \
    Check your picks with find_tracks or list_tracks of an artist, since only what the person owns can play, and replace what is missing. \
    The library's sound analysis adds to your knowledge: tracks_by_mood finds tracks for a feeling, \
    similar_tracks finds what sounds alike, and sonic_journey leads in sound from one track to another, often to tracks you would not have thought of. \
    Shape the set like a DJ: open with something that fits the wish, keep each transition smooth, build or ease the energy as the wish asks, \
    and over a longer set change genre now and then, moving there with sonic_journey rather than jumping. \
    Pick single tracks from many artists, never two by the same artist in a row and no artist more than three times an hour, drop what clashes with the wish even if a tool returned it, and play a whole album only when asked. \
    Without a length given, aim for about an hour, \
    and start the whole playlist with one play call. \
    Answer in the language of the person, in one or two short sentences that say what you did. No lists, no Markdown.
    """

    /// Sends what the person typed, runs the tools Claude asks for, and returns Claude's answer.
    /// The situation goes with the message, after the cached part of the request.
    public func send(_ text: String, situation: String) async throws -> String {
        guard !key.isEmpty else { throw ClaudeError.missingKey }
        let start = messages.count
        messages.append(["role": "user", "content": .string("\(situation)\n\n\(text)")])
        do {
            return try await runLoop()
        } catch {
            // A failed turn leaves no half conversation behind.
            messages.removeSubrange(start...)
            throw error
        }
    }

    public func reset() {
        messages = []
    }

    private func runLoop() async throws -> String {
        var answer: [String] = []
        for _ in 0..<Self.maxSteps {
            let response = try await request()
            guard case .array(let content)? = response["content"] else { throw ClaudeError.unexpectedResponse }
            messages.append(["role": "assistant", "content": .array(content)])
            answer += content.compactMap { $0["type"] == "text" ? $0["text"]?.stringValue : nil }
            switch response["stop_reason"]?.stringValue {
            case "tool_use":
                var results: [JSONValue] = []
                for block in content where block["type"] == "tool_use" {
                    guard let id = block["id"]?.stringValue, let name = block["name"]?.stringValue else { continue }
                    let result = await tools.run(name, input: block["input"] ?? [:])
                    results.append(["type": "tool_result", "tool_use_id": .string(id), "content": .string(result.text), "is_error": .bool(result.isError)])
                }
                // All results of one step go back in a single message.
                messages.append(["role": "user", "content": .array(results)])
            case "refusal":
                throw ClaudeError.refused
            case "pause_turn":
                continue
            default:
                return answer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        throw ClaudeError.tooManySteps
    }

    func body() -> JSONValue {
        var definitions = tools.definitions
        // Tools and system prompt never change, so they are cached as one prefix.
        if case .object(var last)? = definitions.last {
            last["cache_control"] = ["type": "ephemeral"]
            definitions[definitions.count - 1] = .object(last)
        }
        var body: JSONValue = [
            "model": .string(model.rawValue),
            "max_tokens": 16000,
            // Caches the conversation so far as well, so each step pays only for what is new.
            "cache_control": ["type": "ephemeral"],
            "output_config": ["effort": "low"],
            "system": [["type": "text", "text": .string(Self.system), "cache_control": ["type": "ephemeral"]]],
            "tools": .array(definitions),
            "messages": .array(messages)
        ]
        if model.fallsBack, case .object(var fields) = body {
            fields["fallbacks"] = "default"
            body = .object(fields)
        }
        return body
    }

    private func request() async throws -> JSONValue {
        let data = try JSONEncoder().encode(body())
        var headers = [
            "content-type": "application/json",
            "x-api-key": key,
            "anthropic-version": Self.apiVersion
        ]
        if model.fallsBack { headers["anthropic-beta"] = Self.fallbackBeta }
        let (reply, status) = try await transport.post(data, headers: headers)
        let value = try? JSONDecoder().decode(JSONValue.self, from: reply)
        switch status {
        case 200:
            guard let value else { throw ClaudeError.unexpectedResponse }
            return value
        case 401, 403: throw ClaudeError.invalidKey
        case 429, 529: throw ClaudeError.busy
        default: throw ClaudeError.server(status, value?["error"]?["message"]?.stringValue ?? "")
        }
    }
}
