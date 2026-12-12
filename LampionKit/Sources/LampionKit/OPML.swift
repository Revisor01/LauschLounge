import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Subscription lists as podcast apps exchange them.
public enum OPML {
    public struct Entry: Sendable, Hashable {
        public let title: String
        public let feed: URL

        public init(title: String, feed: URL) {
            self.title = title
            self.feed = feed
        }
    }

    /// Every outline with a feed address, also inside folders; the same feed only once.
    public static func entries(in data: Data) throws -> [Entry] {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        let ok = parser.parse()
        guard reader.sawOPML else {
            if !ok, let error = parser.parserError { throw FeedError.malformed(error.localizedDescription) }
            throw FeedError.notAFeed
        }
        var seen = Set<String>()
        return reader.entries.filter { seen.insert($0.feed.absoluteString).inserted }
    }

    public static func document(title: String, entries: [Entry]) -> Data {
        var lines = [
            #"<?xml version="1.0" encoding="UTF-8"?>"#,
            #"<opml version="2.0">"#,
            "  <head><title>\(escape(title))</title></head>",
            "  <body>",
        ]
        for entry in entries {
            let name = escape(entry.title)
            lines.append(#"    <outline type="rss" text="\#(name)" title="\#(name)" xmlUrl="\#(escape(entry.feed.absoluteString))"/>"#)
        }
        lines += ["  </body>", "</opml>", ""]
        return Data(lines.joined(separator: "\n").utf8)
    }

    private static func escape(_ string: String) -> String {
        string.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var entries: [Entry] = []
        var sawOPML = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if name.lowercased() == "opml" { sawOPML = true }
            guard name == "outline" else { return }
            // Apps differ in the attribute's case.
            let address = attributes.first { $0.key.lowercased() == "xmlurl" }?.value
            guard let address, let feed = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let scheme = feed.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
            let title = [attributes["title"], attributes["text"]].compactMap { $0 }.first { !$0.isEmpty } ?? feed.host() ?? address
            entries.append(Entry(title: title, feed: feed))
        }
    }
}

/// Fetches a feed only when it changed since the last time.
public struct FeedFetcher: Sendable {
    /// What the server said about the version held; sent back on the next refresh.
    public struct Validators: Codable, Sendable, Hashable {
        public var etag: String?
        public var lastModified: String?

        public init(etag: String? = nil, lastModified: String? = nil) {
            self.etag = etag
            self.lastModified = lastModified
        }
    }

    public enum Result: Sendable {
        case unchanged
        case updated(PodcastFeed, Validators)
    }

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func request(for feed: URL, validators: Validators?) -> URLRequest {
        var request = URLRequest(url: feed)
        // Some feeds are many megabytes without compression and take half a minute.
        request.timeoutInterval = 120
        request.setValue("Lausch Lounge", forHTTPHeaderField: "User-Agent")
        request.setValue("application/rss+xml, application/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        if let etag = validators?.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified = validators?.lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
        return request
    }

    public static func result(data: Data, response: URLResponse) throws -> Result {
        guard let http = response as? HTTPURLResponse else { throw FeedError.notAFeed }
        if http.statusCode == 304 { return .unchanged }
        guard (200..<300).contains(http.statusCode) else { throw MAError.server(code: http.statusCode, details: "HTTP \(http.statusCode)") }
        let validators = Validators(
            etag: http.value(forHTTPHeaderField: "ETag"),
            lastModified: http.value(forHTTPHeaderField: "Last-Modified")
        )
        return .updated(try PodcastFeed.parse(data), validators)
    }

    public func fetch(_ feed: URL, validators: Validators? = nil) async throws -> Result {
        let (data, response) = try await session.data(for: Self.request(for: feed, validators: validators))
        return try Self.result(data: data, response: response)
    }
}
