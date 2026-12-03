import Foundation

/// Signs in over HTTP and runs single commands without a socket, for widgets and shortcuts.
public struct MAHTTPClient: CommandSending {
    public let address: ServerAddress
    public let token: String?
    private let session: URLSession

    public init(address: ServerAddress, token: String? = nil, session: URLSession = .shared) {
        self.address = address
        self.token = token
        self.session = session
    }

    /// Reads the public server info, to check an address before signing in.
    public func serverInfo() async throws -> ServerInfo {
        var request = URLRequest(url: address.infoURL, timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await load(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MAError.unexpectedResponse }
        do {
            return try JSONDecoder().decode(ServerInfo.self, from: data)
        } catch {
            throw MAError.unexpectedResponse
        }
    }

    /// Signs in with user name and password and returns a session token.
    public func login(username: String, password: String) async throws -> String {
        var request = URLRequest(url: address.loginURL, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Newer servers read the nested credentials, older ones the flat fields.
        let body: JSONValue = [
            "username": .string(username),
            "password": .string(password),
            "credentials": ["username": .string(username), "password": .string(password)]
        ]
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await load(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw MAError.invalidCredentials }
        if status == 503 { throw MAError.setupRequired }
        guard status == 200, let value = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw MAError.unexpectedResponse
        }
        guard let token = value["token"]?.stringValue ?? value["access_token"]?.stringValue else {
            throw MAError.unexpectedResponse
        }
        return token
    }

    public func send(_ command: String, _ args: [String: JSONValue] = [:]) async throws -> JSONValue {
        guard let token else { throw MAError.authenticationFailed }
        var request = URLRequest(url: address.apiURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var body: [String: JSONValue] = ["message_id": "1", "command": .string(command)]
        if !args.isEmpty { body["args"] = .object(args) }
        request.httpBody = try JSONEncoder().encode(JSONValue.object(body))
        let (data, response) = try await load(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw MAError.authenticationFailed }
        guard (200..<300).contains(status) else {
            throw MAError.server(code: status, details: String(decoding: data.prefix(200), as: UTF8.self))
        }
        if data.isEmpty { return .null }
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw MAError.unexpectedResponse }
        if case .object = value, value["message_id"] != nil {
            if let code = value["error_code"] {
                let number = if case .number(let n) = code { Int(n) } else { 0 }
                throw MAError.server(code: number, details: value["details"]?.stringValue ?? "")
            }
            return value["result"] ?? .null
        }
        return value
    }

    private func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw MAError.timedOut
        } catch {
            throw MAError.transport(error.localizedDescription)
        }
    }
}
