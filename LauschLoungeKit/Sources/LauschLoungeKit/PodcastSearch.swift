import Foundation

/// Finds podcasts by name in Apple's public podcast directory, which lists the feed of each show.
public enum PodcastSearch {
    public struct Result: Decodable, Sendable, Hashable, Identifiable {
        public let collectionId: Int
        public let name: String
        public let author: String
        public let feed: URL
        public let artwork: URL?
        public let episodeCount: Int?

        public var id: Int { collectionId }

        enum CodingKeys: String, CodingKey {
            case collectionId, name = "collectionName", author = "artistName", feed = "feedUrl", artwork = "artworkUrl600", episodeCount = "trackCount"
        }
    }

    private struct Response: Decodable {
        let results: [Lossy<Result>]
    }

    public static func request(term: String, country: String) -> URLRequest? {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "media", value: "podcast"),
            URLQueryItem(name: "entity", value: "podcast"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "term", value: term),
        ]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Lausch Lounge", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Shows without a feed address cannot be followed and are left out.
    public static func results(from data: Data) throws -> [Result] {
        try JSONDecoder().decode(Response.self, from: data).results.compactMap(\.value)
    }

    public static func search(_ term: String, country: String = Locale.current.region?.identifier ?? "DE") async throws -> [Result] {
        guard let request = request(term: term, country: country) else { return [] }
        let (data, _) = try await URLSession.shared.data(for: request)
        return try results(from: data)
    }
}
