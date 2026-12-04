import Foundation
import Security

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
        case .unexpectedResponse: String(localized: "Claude sent an answer Lampion cannot read.", bundle: .module)
        }
    }
}

/// A conversation with Claude that can search and play through Music Assistant.
public actor ClaudeAssistant {
    public static let defaultModel = "claude-opus-5-5"
    public static let apiVersion = "2026-10-21"
    /// Turns a declined request over to another model instead of ending it.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"
    static let maxSteps = 12

    private let transport: ClaudeTransport
    private let key: String
    private let model: String
    private let tools: AssistantToolHandler
    /// The conversation as the API saw it; answers go back unchanged, thinking blocks included.
    public private(set) var messages: [JSONValue] = []

    public init(key: String, model: String = ClaudeAssistant.defaultModel, tools: AssistantToolHandler, transport: ClaudeTransport = ClaudeHTTPTransport()) {
        self.key = key
        self.model = model
        self.tools = tools
        self.transport = transport
    }

    static let system = """
    You are the music assistant inside Lampion, an iPhone app for Music Assistant. \
    You find and play music, audiobooks, podcasts and radio, and you control the speakers. \
    Use the tools: search before you play, and play only URIs a search returned. \
    When no speaker is named, use the one the app has chosen. \
    When a request is unclear, pick the most likely meaning and act; ask only when nothing fits. \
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
        return [
            "model": .string(model),
            "max_tokens": 16000,
            // Caches the conversation so far as well, so each step pays only for what is new.
            "cache_control": ["type": "ephemeral"],
            "output_config": ["effort": "low"],
            "fallbacks": "default",
            "system": [["type": "text", "text": .string(Self.system), "cache_control": ["type": "ephemeral"]]],
            "tools": .array(definitions),
            "messages": .array(messages)
        ]
    }

    private func request() async throws -> JSONValue {
        let data = try JSONEncoder().encode(body())
        let (reply, status) = try await transport.post(data, headers: [
            "content-type": "application/json",
            "x-api-key": key,
            "anthropic-version": Self.apiVersion,
            "anthropic-beta": Self.fallbackBeta
        ])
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

/// The API key, kept in the keychain of this device only.
public struct ClaudeKeyStore: Sendable {
    private let service = "de.godsapp.lampion.claude"

    public init() {}

    public var key: String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves the key; an empty one removes it.
    public func save(_ key: String) {
        SecItemDelete(baseQuery as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var item = baseQuery
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "default"]
    }
}
