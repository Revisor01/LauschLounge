import Foundation

/// Internet radio stations from the public radio-browser.info directory, which needs no key.
public enum RadioBrowser {
    /// Mirrors tried in order; the directory asks apps to spread load over its servers rather than pin one.
    public static let defaultHosts = ["de1.api.radio-browser.info", "de2.api.radio-browser.info", "all.api.radio-browser.info"]
    public static let userAgent = "Lausch Lounge"
    public static let provider = "radio"

    /// How a station list is ranked.
    public enum Ranking: String, Sendable {
        case votes, clicks = "clickcount", trend = "clicktrend", name
    }

    /// A station as the directory lists it.
    public struct Station: Decodable, Sendable, Hashable, Identifiable {
        public let uuid: String
        public let name: String
        public let url: String
        public let urlResolved: String
        public let homepage: String
        public let favicon: String
        public let tags: [String]
        public let country: String
        public let countryCode: String
        public let language: String
        public let codec: String
        public let bitrate: Int
        public let hls: Bool
        public let lastCheckOK: Bool
        public let votes: Int
        public let clickCount: Int

        public var id: String { uuid }

        /// The resolved stream, or the listed address when the directory could not resolve a playlist.
        public var streamURL: String? {
            let resolved = urlResolved.trimmingCharacters(in: .whitespaces)
            if !resolved.isEmpty { return resolved }
            let plain = url.trimmingCharacters(in: .whitespaces)
            return plain.isEmpty ? nil : plain
        }

        enum CodingKeys: String, CodingKey {
            case uuid = "stationuuid", name, url, urlResolved = "url_resolved", homepage, favicon, tags, country
            case countryCode = "countrycode", language, codec, bitrate, hls, lastCheckOK = "lastcheckok", votes, clickCount = "clickcount"
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            uuid = try c.decode(String.self, forKey: .uuid)
            name = (try c.decodeIfPresent(String.self, forKey: .name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
            urlResolved = try c.decodeIfPresent(String.self, forKey: .urlResolved) ?? ""
            homepage = try c.decodeIfPresent(String.self, forKey: .homepage) ?? ""
            favicon = try c.decodeIfPresent(String.self, forKey: .favicon) ?? ""
            tags = (try c.decodeIfPresent(String.self, forKey: .tags) ?? "")
                .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            country = try c.decodeIfPresent(String.self, forKey: .country) ?? ""
            countryCode = try c.decodeIfPresent(String.self, forKey: .countryCode) ?? ""
            language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
            codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
            bitrate = (try? c.decodeIfPresent(Int.self, forKey: .bitrate)) ?? 0
            hls = ((try? c.decodeIfPresent(Int.self, forKey: .hls)) ?? 0) == 1
            lastCheckOK = ((try? c.decodeIfPresent(Int.self, forKey: .lastCheckOK)) ?? 1) == 1
            votes = (try? c.decodeIfPresent(Int.self, forKey: .votes)) ?? 0
            clickCount = (try? c.decodeIfPresent(Int.self, forKey: .clickCount)) ?? 0
        }

        /// The station as an item the player and the lists understand.
        public var mediaItem: MediaItem? {
            guard let stream = streamURL else { return nil }
            let images = favicon.isEmpty ? [] : [MediaImage(type: "thumb", path: favicon, provider: RadioBrowser.provider, remotelyAccessible: true)]
            let format = [codec, bitrate > 0 ? "\(bitrate) kbps" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
            let details = ItemDetails(
                description: format.isEmpty ? nil : format,
                genres: tags,
                links: LinkPolicy.webPage(homepage) == nil ? [] : [ItemLink(type: "website", url: homepage)]
            )
            return MediaItem(
                itemId: uuid, provider: RadioBrowser.provider, name: name, uri: "radio://station/\(uuid)", mediaType: .radio,
                images: images,
                providerMappings: [ProviderMapping(itemId: uuid, providerDomain: RadioBrowser.provider, providerInstance: RadioBrowser.provider, url: stream)],
                publisher: country.isEmpty ? nil : country,
                details: details
            )
        }
    }

    /// The answer to a play being counted, carrying the stream to open.
    public struct ClickResult: Decodable, Sendable, Equatable {
        public let ok: Bool
        public let url: String?
        public let message: String?
    }

    // MARK: Requests

    public static func searchRequest(name: String, limit: Int = 50, offset: Int = 0, host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/stations/search", query: [
            ("name", name), ("hidebroken", "true"), ("order", Ranking.votes.rawValue), ("reverse", "true"),
            ("limit", String(limit)), ("offset", String(offset)),
        ])
    }

    /// The most popular stations of a country, by ISO 3166-1 code.
    public static func topRequest(countryCode: String, by ranking: Ranking = .votes, limit: Int = 50, host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/stations/search", query: [
            ("countrycode", countryCode.uppercased()), ("hidebroken", "true"), ("order", ranking.rawValue), ("reverse", "true"),
            ("limit", String(limit)),
        ])
    }

    public static func tagRequest(_ tag: String, limit: Int = 50, host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/stations/bytag/\(encodePath(tag.lowercased()))", query: [
            ("hidebroken", "true"), ("order", Ranking.votes.rawValue), ("reverse", "true"), ("limit", String(limit)),
        ])
    }

    /// Stations by id, for stored favourites.
    public static func stationsRequest(uuids: [String], host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/stations/byuuid", query: [("uuids", uuids.joined(separator: ","))])
    }

    /// Counts a play with the directory, as it asks apps to do whenever a station starts.
    public static func clickRequest(uuid: String, host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/url/\(encodePath(uuid))", query: [])
    }

    /// The directory's own list of mirrors.
    public static func serversRequest(host: String = defaultHosts[0]) -> URLRequest {
        request(host: host, path: "/json/servers", query: [])
    }

    // MARK: Parsing

    /// Stations that failed the directory's last check or carry no stream are left out.
    public static func stations(from data: Data) throws -> [Station] {
        try JSONDecoder().decode([Lossy<Station>].self, from: data)
            .compactMap(\.value)
            .filter { $0.lastCheckOK && $0.streamURL != nil }
    }

    public static func items(from data: Data) throws -> [MediaItem] {
        try stations(from: data).compactMap(\.mediaItem)
    }

    public static func clickResult(from data: Data) throws -> ClickResult {
        try JSONDecoder().decode(ClickResult.self, from: data)
    }

    /// Mirror host names, without duplicates from IPv4 and IPv6 entries.
    public static func hosts(from data: Data) throws -> [String] {
        struct Server: Decodable { let name: String }
        var seen = Set<String>()
        return try JSONDecoder().decode([Server].self, from: data).map(\.name).filter { seen.insert($0).inserted }
    }

    /// The uuid inside a `radio://station/<uuid>` address.
    public static func uuid(fromURI uri: String) -> String? {
        let prefix = "radio://station/"
        guard uri.hasPrefix(prefix) else { return nil }
        let id = String(uri.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    // MARK: Helpers

    private static func request(host: String, path: String, query: [(String, String)]) -> URLRequest {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = path
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func encodePath(_ segment: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }
}

/// Loads stations, moving on to the next mirror when one does not answer.
public actor RadioBrowserClient {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let hosts: [String]
    private let transport: Transport
    private var preferred = 0

    public init(hosts: [String] = RadioBrowser.defaultHosts, transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }) {
        self.hosts = hosts.isEmpty ? RadioBrowser.defaultHosts : hosts
        self.transport = transport
    }

    public func search(_ name: String, limit: Int = 50) async throws -> [MediaItem] {
        try RadioBrowser.items(from: await load { RadioBrowser.searchRequest(name: name, limit: limit, host: $0) })
    }

    public func top(countryCode: String, by ranking: RadioBrowser.Ranking = .votes, limit: Int = 50) async throws -> [MediaItem] {
        try RadioBrowser.items(from: await load { RadioBrowser.topRequest(countryCode: countryCode, by: ranking, limit: limit, host: $0) })
    }

    public func stations(tag: String, limit: Int = 50) async throws -> [MediaItem] {
        try RadioBrowser.items(from: await load { RadioBrowser.tagRequest(tag, limit: limit, host: $0) })
    }

    /// Stations in the order asked for; the directory answers in its own order.
    public func stations(uuids: [String]) async throws -> [MediaItem] {
        guard !uuids.isEmpty else { return [] }
        let found = try RadioBrowser.items(from: await load { RadioBrowser.stationsRequest(uuids: uuids, host: $0) })
        let byId = Dictionary(found.map { ($0.itemId, $0) }, uniquingKeysWith: { first, _ in first })
        return uuids.compactMap { byId[$0] }
    }

    /// Counts a play; returns the stream the directory hands out for it.
    @discardableResult
    public func click(uuid: String) async throws -> RadioBrowser.ClickResult {
        try RadioBrowser.clickResult(from: await load { RadioBrowser.clickRequest(uuid: uuid, host: $0) })
    }

    private func load(_ make: (String) -> URLRequest) async throws -> Data {
        var lastError: Error = MAError.unexpectedResponse
        for step in 0..<hosts.count {
            let index = (preferred + step) % hosts.count
            do {
                let (data, response) = try await transport(make(hosts[index]))
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if (500..<600).contains(status) {
                    lastError = MAError.server(code: status, details: "HTTP \(status)")
                    continue
                }
                guard (200..<300).contains(status) else { throw MAError.server(code: status, details: "HTTP \(status)") }
                preferred = index
                return data
            } catch let error as MAError {
                throw error
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}
