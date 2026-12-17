import Foundation

/// A provider instance as the server lists it: a music source, a player type, a metadata service.
public struct ProviderInstance: Codable, Sendable, Hashable, Identifiable {
    public let type: String
    public let domain: String
    public let instanceId: String
    public let name: String
    public let available: Bool
    public let supportedFeatures: [String]

    public var id: String { instanceId }

    enum CodingKeys: String, CodingKey {
        case type, domain, instanceId = "instance_id", name, available
        case supportedFeatures = "supported_features"
    }

    public init(type: String, domain: String, instanceId: String, name: String, available: Bool = true, supportedFeatures: [String] = []) {
        self.type = type
        self.domain = domain
        self.instanceId = instanceId
        self.name = name
        self.available = available
        self.supportedFeatures = supportedFeatures
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domain = try c.decode(String.self, forKey: .domain)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        instanceId = try c.decodeIfPresent(String.self, forKey: .instanceId) ?? domain
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? domain
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? true
        supportedFeatures = (try? c.decodeIfPresent([String].self, forKey: .supportedFeatures)) ?? []
    }

    /// Whether this instance holds music: it has library tracks or albums and is not a spoken-word service.
    public var isMusicSource: Bool {
        guard type == "music", !MediaSource.spokenWordDomains.contains(domain) else { return false }
        return supportedFeatures.contains("library_tracks") || supportedFeatures.contains("library_albums")
    }

    /// The mark to show for items of this instance.
    public var source: MediaSource { MediaSource(domain: domain) }
}

public extension Array where Element == ProviderInstance {
    /// The instances the music area lists and filters by, in a stable order.
    var musicSources: [ProviderInstance] {
        filter(\.isMusicSource).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Where an item comes from, reduced to what a badge needs.
public struct MediaSource: Sendable, Hashable, Identifiable {
    /// Groups of sources that share a look.
    public enum Kind: String, Sendable {
        case plex, subsonic, jellyfin, builtin, local, spokenWord, other
    }

    public let domain: String

    public var id: String { domain }

    public init(domain: String) {
        self.domain = domain
    }

    /// The domain of a provider string, which is either a domain or an instance id like "spotify--abc".
    public init?(provider: String) {
        guard !provider.isEmpty, provider != "library" else { return nil }
        domain = provider.components(separatedBy: "--").first ?? provider
    }

    /// Services that only carry audiobooks and podcasts; their items stay out of the music area.
    public static let spokenWordDomains: Set<String> = [
        "audiobookshelf", "abs", "feed", "audible", "ard_audiothek", "overcast", "podcastfeed", "itunes_podcasts", "gpodder"
    ]

    private static let localDomains: Set<String> = ["filesystem_local", "filesystem_smb", "filesystem_nfs"]

    private static let names: [String: String] = [
        "plex": "Plex", "spotify": "Spotify", "spotify_connect": "Spotify Connect", "builtin": "Music Assistant",
        "tidal": "Tidal", "qobuz": "Qobuz", "deezer": "Deezer", "apple_music": "Apple Music",
        "ytmusic": "YouTube Music", "soundcloud": "SoundCloud", "jellyfin": "Jellyfin", "subsonic": "Subsonic",
        "opensubsonic": "OpenSubsonic", "tunein": "TuneIn", "radiobrowser": "Radio Browser",
        "audiobookshelf": "Audiobookshelf", "abs": "Audiobookshelf", "feed": "Podcast", "radio": "Radio", "audible": "Audible", "ard_audiothek": "ARD Audiothek",
        "overcast": "Overcast", "filesystem_local": "Local files", "filesystem_smb": "Network share",
        "filesystem_nfs": "Network share"
    ]

    public var kind: Kind {
        switch domain {
        case "plex": .plex
        case "subsonic", "opensubsonic": .subsonic
        case "jellyfin": .jellyfin
        case "builtin": .builtin
        case _ where Self.localDomains.contains(domain): .local
        case _ where Self.spokenWordDomains.contains(domain): .spokenWord
        default: .other
        }
    }

    /// A readable name; unknown domains are spelled out from their identifier.
    public var name: String {
        if let known = Self.names[domain] { return known }
        return domain.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// One or two letters standing in for a logo.
    public var monogram: String {
        let words = name.split(separator: " ")
        if words.count >= 2 { return words.prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined() }
        return String(name.prefix(1)).uppercased()
    }

    /// An SF Symbol where a letter would say less than a picture.
    public var symbolName: String? {
        switch kind {
        case .local: "internaldrive"
        default: nil
        }
    }

    public var isSpokenWordOnly: Bool { kind == .spokenWord }
}

public extension MediaItem {
    /// The sources that have this item, in the server's order, each domain once.
    var sources: [MediaSource] {
        var seen = Set<String>()
        let mapped = providerMappings.filter(\.available).map { MediaSource(domain: $0.providerDomain) }
        let all = mapped.isEmpty ? [MediaSource(provider: provider)].compactMap { $0 } : mapped
        return all.filter { seen.insert($0.domain).inserted }
    }

    /// Whether the item belongs in the music area: false only when every source is a spoken-word service.
    var isMusicSource: Bool {
        let all = providerMappings.isEmpty
            ? [MediaSource(provider: provider)].compactMap { $0 }
            : providerMappings.map { MediaSource(domain: $0.providerDomain) }
        return all.isEmpty || all.contains { !$0.isSpokenWordOnly }
    }

    /// Whether one of the item's sources is the given provider instance or domain.
    func isAvailable(on provider: String) -> Bool {
        providerMappings.contains { $0.providerInstance == provider || $0.providerDomain == provider }
            || self.provider == provider
    }

    /// The library's own id, which removing a favorite needs.
    var libraryItemId: String? { provider == "library" ? itemId : nil }

    /// A stand-in item for a referenced artist or album, enough to open its page.
    init(reference: ItemReference, as mediaType: MediaType) {
        self.init(
            itemId: reference.itemId, provider: reference.provider, name: reference.name,
            uri: reference.uri ?? "\(reference.provider)://\(mediaType.rawValue)/\(reference.itemId)",
            mediaType: mediaType, images: reference.image.map { [$0] } ?? []
        )
    }
}

public extension Sequence where Element == MediaItem {
    /// Drops everything that only exists on audiobook and podcast services.
    var musicOnly: [MediaItem] { filter(\.isMusicSource) }
}

/// Tracks of an album grouped by disc, in playing order.
public struct DiscGroup: Sendable, Hashable, Identifiable {
    public let disc: Int
    public let tracks: [MediaItem]

    public var id: Int { disc }

    /// Groups tracks by disc number; tracks without one count as disc 1.
    public static func group(_ tracks: [MediaItem]) -> [DiscGroup] {
        let byDisc = Dictionary(grouping: tracks) { max($0.discNumber ?? 1, 1) }
        return byDisc.keys.sorted().map { disc in
            DiscGroup(disc: disc, tracks: (byDisc[disc] ?? []).enumerated().sorted { a, b in
                let left = a.element.trackNumber ?? Int.max, right = b.element.trackNumber ?? Int.max
                return left == right ? a.offset < b.offset : left < right
            }.map(\.element))
        }
    }
}

/// Bars for the waveform scrubber.
public struct WaveformSamples: Sendable, Hashable {
    public let values: [Float]
    /// False when the bars are a pattern made from the item's address instead of measured audio.
    public let isMeasured: Bool

    public init(values: [Float], isMeasured: Bool) {
        self.values = values
        self.isMeasured = isMeasured
    }

    /// Reduces measured energy to the wanted number of bars, scaled so the loudest bar is 1.
    public static func resampled(_ energy: [Double], count: Int) -> [Float] {
        guard count > 0, !energy.isEmpty else { return [] }
        var bars: [Double] = []
        bars.reserveCapacity(count)
        for index in 0..<count {
            let start = index * energy.count / count
            let end = max(start + 1, (index + 1) * energy.count / count)
            let slice = energy[start..<min(end, energy.count)]
            bars.append(slice.reduce(0, +) / Double(slice.count))
        }
        let peak = bars.max() ?? 0
        guard peak > 0 else { return bars.map { _ in 0 } }
        return bars.map { Float(min(max($0 / peak, 0), 1)) }
    }

    /// A pattern that is the same for the same seed every time; it looks like audio but measures nothing.
    public static func decorative(seed: String, count: Int) -> [Float] {
        guard count > 0 else { return [] }
        var state: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in seed.utf8 { state = (state ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 40) / Double(1 << 24)
        }
        var raw: [Double] = []
        var level = 0.5
        for _ in 0..<count {
            // A random walk keeps neighbouring bars close, as loudness does in real music.
            level = min(max(level + (next() - 0.5) * 0.5, 0.15), 1)
            raw.append(level * (0.75 + next() * 0.25))
        }
        return raw.enumerated().map { index, value in
            let edge = min(Double(index + 1), Double(count - index)) / (Double(count) * 0.06)
            return Float(min(max(value * min(edge, 1), 0.08), 1))
        }
    }
}
