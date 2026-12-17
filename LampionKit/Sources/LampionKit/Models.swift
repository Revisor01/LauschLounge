import Foundation

/// An enum backed by server strings that survives values added in later server versions.
public protocol LenientStringEnum: RawRepresentable, Codable, Sendable, Hashable where RawValue == String {
    static var unknown: Self { get }
}

public extension LenientStringEnum {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Playback state of a player or queue.
public enum PlaybackState: String, LenientStringEnum {
    case idle, paused, playing, unknown
}

/// Repeat mode of a queue.
public enum RepeatMode: String, LenientStringEnum, CaseIterable {
    case off, one, all, unknown
}

/// How new media joins a queue.
public enum QueueOption: String, LenientStringEnum {
    case play, replace, next
    case replaceNext = "replace_next"
    case add, unknown
}

/// Kind of a media item.
public enum MediaType: String, LenientStringEnum {
    case artist, album, track, playlist, radio, audiobook, podcast
    case podcastEpisode = "podcast_episode"
    case folder, genre, unknown
}

/// The first message a server sends on a new connection.
public struct ServerInfo: Codable, Sendable, Equatable {
    public let serverId: String
    public let serverVersion: String
    public let schemaVersion: Int
    public let minSupportedSchemaVersion: Int?
    public let baseUrl: String?
    public let internalUrl: String?
    public let externalUrl: String?
    public let name: String?
    public let onboardDone: Bool?
    public let homeassistantAddon: Bool?

    enum CodingKeys: String, CodingKey {
        case serverId = "server_id", serverVersion = "server_version", schemaVersion = "schema_version"
        case minSupportedSchemaVersion = "min_supported_schema_version", baseUrl = "base_url"
        case internalUrl = "internal_url", externalUrl = "external_url", name
        case onboardDone = "onboard_done", homeassistantAddon = "homeassistant_addon"
    }

    /// Lowest schema this app speaks: authentication arrived with schema 28.
    public static let minimumSchema = 28

    /// Whether this app can talk to the server.
    public var isSupported: Bool { schemaVersion >= Self.minimumSchema }
}

/// An image attached to a media item.
public struct MediaImage: Codable, Sendable, Hashable {
    public let type: String
    public let path: String
    public let provider: String
    public let remotelyAccessible: Bool
    public let proxyId: String?

    public init(type: String = "thumb", path: String, provider: String, remotelyAccessible: Bool = false, proxyId: String? = nil) {
        self.type = type
        self.path = path
        self.provider = provider
        self.remotelyAccessible = remotelyAccessible
        self.proxyId = proxyId
    }

    enum CodingKeys: String, CodingKey {
        case type, path, provider, remotelyAccessible = "remotely_accessible", proxyId = "proxy_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "thumb"
        path = try c.decode(String.self, forKey: .path)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        remotelyAccessible = try c.decodeIfPresent(Bool.self, forKey: .remotelyAccessible) ?? false
        proxyId = try c.decodeIfPresent(String.self, forKey: .proxyId)
    }
}

/// A light reference to another item, as servers send for artists, albums and containers.
public struct ItemReference: Codable, Sendable, Hashable {
    public let itemId: String
    public let provider: String
    public let name: String
    public let uri: String?
    public let mediaType: MediaType
    public let image: MediaImage?

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id", provider, name, uri, mediaType = "media_type", image
    }

    public init(itemId: String, provider: String, name: String, uri: String? = nil, mediaType: MediaType = .unknown, image: MediaImage? = nil) {
        self.itemId = itemId
        self.provider = provider
        self.name = name
        self.uri = uri
        self.mediaType = mediaType
        self.image = image
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = try c.decodeLenientString(forKey: .itemId)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        uri = try c.decodeIfPresent(String.self, forKey: .uri)
        mediaType = try c.decodeIfPresent(MediaType.self, forKey: .mediaType) ?? .unknown
        image = try c.decodeIfPresent(MediaImage.self, forKey: .image)
    }
}

/// A library or provider item: track, album, artist, playlist, radio station, audiobook, podcast or episode.
public struct MediaItem: Codable, Sendable, Hashable, Identifiable {
    public let itemId: String
    public let provider: String
    public let name: String
    public let version: String?
    public let uri: String
    public let mediaType: MediaType
    public let images: [MediaImage]
    public let artists: [ItemReference]
    public let album: ItemReference?
    public let podcast: ItemReference?
    public let authors: [String]
    public let duration: Double?
    public let year: Int?
    public let favorite: Bool?
    public let resumePositionMs: Int?
    public let fullyPlayed: Bool?
    public let trackNumber: Int?
    public let discNumber: Int?
    public var providerMappings: [ProviderMapping]
    public let narrators: [String]
    public let publisher: String?
    public let details: ItemDetails

    public var id: String { uri }

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id", provider, name, version, uri, mediaType = "media_type", metadata, image
        case artists, album, podcast, authors, duration, year, favorite
        case resumePositionMs = "resume_position_ms", fullyPlayed = "fully_played"
        case trackNumber = "track_number", discNumber = "disc_number"
        case providerMappings = "provider_mappings", narrators, publisher
    }

    enum MetadataKeys: String, CodingKey {
        case images, description, genres, chapters, links, releaseDate = "release_date", bytes, added, plays, lastPlayed = "last_played", language
    }

    public init(
        itemId: String, provider: String, name: String, uri: String, mediaType: MediaType,
        images: [MediaImage] = [], artists: [ItemReference] = [], album: ItemReference? = nil,
        duration: Double? = nil, resumePositionMs: Int? = nil, fullyPlayed: Bool? = nil,
        providerMappings: [ProviderMapping] = [], podcast: ItemReference? = nil, publisher: String? = nil,
        details: ItemDetails = ItemDetails(), year: Int? = nil, trackNumber: Int? = nil, discNumber: Int? = nil,
        authors: [String] = [], narrators: [String] = []
    ) {
        self.itemId = itemId
        self.provider = provider
        self.name = name
        self.version = nil
        self.uri = uri
        self.mediaType = mediaType
        self.images = images
        self.artists = artists
        self.album = album
        self.podcast = podcast
        self.authors = authors
        self.duration = duration
        self.year = year
        self.favorite = nil
        self.resumePositionMs = resumePositionMs
        self.fullyPlayed = fullyPlayed
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.providerMappings = providerMappings
        self.narrators = narrators
        self.publisher = publisher
        self.details = details
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = try c.decodeLenientString(forKey: .itemId)
        provider = try c.decodeIfPresent(String.self, forKey: .provider) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        version = try c.decodeIfPresent(String.self, forKey: .version).flatMap { $0.isEmpty ? nil : $0 }
        mediaType = try c.decodeIfPresent(MediaType.self, forKey: .mediaType) ?? .unknown
        uri = try c.decodeIfPresent(String.self, forKey: .uri) ?? "\(provider)://\(mediaType.rawValue)/\(itemId)"
        var images: [MediaImage] = []
        if let metadata = try? c.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata) {
            images = (try? metadata.decodeIfPresent([MediaImage].self, forKey: .images)) ?? []
        }
        if images.isEmpty, let single = try? c.decodeIfPresent(MediaImage.self, forKey: .image) {
            images = [single]
        }
        self.images = images
        artists = (try? c.decodeIfPresent([ItemReference].self, forKey: .artists)) ?? []
        album = try? c.decodeIfPresent(ItemReference.self, forKey: .album)
        podcast = try? c.decodeIfPresent(ItemReference.self, forKey: .podcast)
        authors = (try? c.decodeIfPresent([NameOrReference].self, forKey: .authors))?.map(\.name) ?? []
        duration = try? c.decodeIfPresent(Double.self, forKey: .duration)
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        favorite = try? c.decodeIfPresent(Bool.self, forKey: .favorite)
        resumePositionMs = try? c.decodeIfPresent(Int.self, forKey: .resumePositionMs)
        fullyPlayed = try? c.decodeIfPresent(Bool.self, forKey: .fullyPlayed)
        trackNumber = try? c.decodeIfPresent(Int.self, forKey: .trackNumber)
        discNumber = try? c.decodeIfPresent(Int.self, forKey: .discNumber)
        providerMappings = (try? c.decodeIfPresent([Lossy<ProviderMapping>].self, forKey: .providerMappings))?.compactMap(\.value) ?? []
        narrators = (try? c.decodeIfPresent([NameOrReference].self, forKey: .narrators))?.map(\.name) ?? []
        publisher = (try? c.decodeIfPresent(String.self, forKey: .publisher)).flatMap { $0?.isEmpty == false ? $0 : nil }
        details = (try? c.decodeIfPresent(ItemDetails.self, forKey: .metadata)) ?? ItemDetails()
    }

    /// Writes every field the decoder reads, so items survive the disk cache unchanged.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(itemId, forKey: .itemId)
        try c.encode(provider, forKey: .provider)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(version, forKey: .version)
        try c.encode(uri, forKey: .uri)
        try c.encode(mediaType, forKey: .mediaType)
        var metadata = c.nestedContainer(keyedBy: MetadataKeys.self, forKey: .metadata)
        try metadata.encode(images, forKey: .images)
        try metadata.encodeIfPresent(details.description, forKey: .description)
        try metadata.encode(details.genres, forKey: .genres)
        try metadata.encode(details.chapters, forKey: .chapters)
        try metadata.encode(details.links, forKey: .links)
        try metadata.encodeIfPresent(details.releaseDate, forKey: .releaseDate)
        try metadata.encodeIfPresent(details.bytes, forKey: .bytes)
        try metadata.encodeIfPresent(details.added, forKey: .added)
        try metadata.encodeIfPresent(details.plays, forKey: .plays)
        try metadata.encodeIfPresent(details.lastPlayed, forKey: .lastPlayed)
        try metadata.encodeIfPresent(details.language, forKey: .language)
        try c.encode(artists, forKey: .artists)
        try c.encodeIfPresent(album, forKey: .album)
        try c.encodeIfPresent(podcast, forKey: .podcast)
        try c.encode(authors, forKey: .authors)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(favorite, forKey: .favorite)
        try c.encodeIfPresent(resumePositionMs, forKey: .resumePositionMs)
        try c.encodeIfPresent(fullyPlayed, forKey: .fullyPlayed)
        try c.encodeIfPresent(trackNumber, forKey: .trackNumber)
        try c.encodeIfPresent(discNumber, forKey: .discNumber)
        try c.encode(providerMappings, forKey: .providerMappings)
        try c.encode(narrators, forKey: .narrators)
        try c.encodeIfPresent(publisher, forKey: .publisher)
    }

    /// Whether the item comes from the server's own library rather than straight from a streaming provider.
    public var isInLibrary: Bool { provider == "library" || uri.hasPrefix("library://") }

    /// Artist names joined for display; for audiobooks the authors.
    public var subtitle: String {
        let names = artists.map(\.name).filter { !$0.isEmpty }
        if !names.isEmpty { return names.joined(separator: ", ") }
        if !authors.isEmpty { return authors.joined(separator: ", ") }
        return podcast?.name ?? album?.name ?? ""
    }

    /// The preferred square artwork.
    public var thumb: MediaImage? {
        images.first { $0.type == "thumb" } ?? images.first ?? album?.image ?? podcast?.image
    }

    /// Share of the item already heard, for audiobooks and episodes.
    public var progress: Double? {
        guard let resume = resumePositionMs, let duration, duration > 0, fullyPlayed != true else { return nil }
        let value = Double(resume) / 1000 / duration
        return value > 0 ? min(value, 1) : nil
    }
}

/// Audiobook authors arrive as plain strings or as artist references.
private struct NameOrReference: Decodable {
    let name: String
    init(from decoder: Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            self.name = name
        } else {
            self.name = try ItemReference(from: decoder).name
        }
    }
}

/// What a player is playing right now, as the player itself reports it.
public struct PlayerMedia: Codable, Sendable, Hashable {
    public let uri: String
    public let mediaType: MediaType
    public let title: String?
    public let artist: String?
    public let album: String?
    public let imageUrl: String?
    public let duration: Double?
    public let queueId: String?

    enum CodingKeys: String, CodingKey {
        case uri, mediaType = "media_type", title, artist, album, imageUrl = "image_url", duration
        case queueId = "source_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uri = try c.decodeIfPresent(String.self, forKey: .uri) ?? ""
        mediaType = try c.decodeIfPresent(MediaType.self, forKey: .mediaType) ?? .unknown
        title = try c.decodeIfPresent(String.self, forKey: .title)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        album = try c.decodeIfPresent(String.self, forKey: .album)
        imageUrl = try c.decodeIfPresent(String.self, forKey: .imageUrl)
        duration = try? c.decodeIfPresent(Double.self, forKey: .duration)
        queueId = try c.decodeIfPresent(String.self, forKey: .queueId)
    }
}

/// A speaker or group that Music Assistant can play on.
public struct Player: Codable, Sendable, Hashable, Identifiable {
    public let playerId: String
    public let name: String
    public let type: String
    public let available: Bool
    public let playbackState: PlaybackState
    public let volumeLevel: Int?
    public let volumeMuted: Bool?
    public let powered: Bool?
    public let activeSource: String?
    public let currentMedia: PlayerMedia?
    public let syncedTo: String?
    public let groupMembers: [String]
    /// Players the server can play in sync with this one.
    public let canGroupWith: [String]
    public let hidden: Bool
    public let enabled: Bool
    public let icon: String?
    public let sleepTimerExpiresAt: Double?

    public var id: String { playerId }

    enum CodingKeys: String, CodingKey {
        case playerId = "player_id", name, type, available, playbackState = "playback_state", state
        case volumeLevel = "volume_level", volumeMuted = "volume_muted", powered
        case activeSource = "active_source", currentMedia = "current_media", syncedTo = "synced_to"
        case groupMembers = "group_members", canGroupWith = "can_group_with", hidden = "hide_in_ui", enabled, icon
        case displayName = "display_name", sleepTimerExpiresAt = "sleep_timer_expires_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        playerId = try c.decode(String.self, forKey: .playerId)
        let display = try c.decodeIfPresent(String.self, forKey: .displayName)
        let plainName = try c.decodeIfPresent(String.self, forKey: .name)
        name = display ?? plainName ?? playerId
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "player"
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? true
        // Older servers named the field "state".
        let legacyState = try c.decodeIfPresent(PlaybackState.self, forKey: .state)
        playbackState = try c.decodeIfPresent(PlaybackState.self, forKey: .playbackState) ?? legacyState ?? .idle
        volumeLevel = try? c.decodeIfPresent(Int.self, forKey: .volumeLevel)
        volumeMuted = try c.decodeIfPresent(Bool.self, forKey: .volumeMuted)
        powered = try c.decodeIfPresent(Bool.self, forKey: .powered)
        activeSource = try c.decodeIfPresent(String.self, forKey: .activeSource)
        currentMedia = try? c.decodeIfPresent(PlayerMedia.self, forKey: .currentMedia)
        syncedTo = try c.decodeIfPresent(String.self, forKey: .syncedTo)
        groupMembers = (try? c.decodeIfPresent([String].self, forKey: .groupMembers)) ?? []
        canGroupWith = (try? c.decodeIfPresent([String].self, forKey: .canGroupWith)) ?? []
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        icon = try c.decodeIfPresent(String.self, forKey: .icon)
        sleepTimerExpiresAt = try? c.decodeIfPresent(Double.self, forKey: .sleepTimerExpiresAt)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(playerId, forKey: .playerId)
        try c.encode(name, forKey: .name)
        try c.encode(type, forKey: .type)
        try c.encode(available, forKey: .available)
        try c.encode(playbackState, forKey: .playbackState)
        try c.encodeIfPresent(volumeLevel, forKey: .volumeLevel)
        try c.encode(hidden, forKey: .hidden)
        try c.encode(enabled, forKey: .enabled)
    }

    /// The other players that play along with this one; the server lists the leader itself among the members.
    public var followers: [String] { groupMembers.filter { $0 != playerId } }

    /// Whether the player belongs in a picker: enabled, visible and not a passive group member.
    public var isSelectable: Bool { enabled && !hidden && syncedTo == nil }

    /// The queue that drives this player.
    public var queueId: String { activeSource ?? playerId }
}

/// One entry of a play queue.
public struct QueueItem: Codable, Sendable, Hashable, Identifiable {
    public let queueItemId: String
    public let name: String
    public let duration: Double?
    public let mediaItem: MediaItem?
    public let image: MediaImage?
    public let index: Int?

    public var id: String { queueItemId }

    enum CodingKeys: String, CodingKey {
        case queueItemId = "queue_item_id", name, duration, mediaItem = "media_item", image, index
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        queueItemId = try c.decode(String.self, forKey: .queueItemId)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        duration = try? c.decodeIfPresent(Double.self, forKey: .duration)
        mediaItem = try? c.decodeIfPresent(MediaItem.self, forKey: .mediaItem)
        image = try? c.decodeIfPresent(MediaImage.self, forKey: .image)
        index = try? c.decodeIfPresent(Int.self, forKey: .index)
    }

    /// Title for display, preferring the media item's own name.
    public var title: String { mediaItem?.name ?? name }

    /// Artist line for display.
    public var subtitle: String { mediaItem?.subtitle ?? "" }

    /// Artwork for display.
    public var artwork: MediaImage? { image ?? mediaItem?.thumb }
}

/// The play queue of a player, with its position.
public struct PlayerQueue: Codable, Sendable, Hashable, Identifiable {
    public let queueId: String
    public let displayName: String
    public let available: Bool
    public let active: Bool
    public let state: PlaybackState
    public let shuffleEnabled: Bool
    public let repeatMode: RepeatMode
    public let currentIndex: Int?
    public let currentItem: QueueItem?
    public let nextItem: QueueItem?
    public let elapsedTime: Double
    public let elapsedTimeLastUpdated: Double?
    public let playbackSpeed: Double
    public let itemCount: Int

    public var id: String { queueId }

    enum CodingKeys: String, CodingKey {
        case queueId = "queue_id", displayName = "display_name", available, active, state
        case shuffleEnabled = "shuffle_enabled", repeatMode = "repeat_mode", currentIndex = "current_index"
        case currentItem = "current_item", nextItem = "next_item", elapsedTime = "elapsed_time"
        case elapsedTimeLastUpdated = "elapsed_time_last_updated", playbackSpeed = "playback_speed"
        case itemCount = "items"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        queueId = try c.decode(String.self, forKey: .queueId)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? queueId
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? true
        active = try c.decodeIfPresent(Bool.self, forKey: .active) ?? false
        state = try c.decodeIfPresent(PlaybackState.self, forKey: .state) ?? .idle
        shuffleEnabled = try c.decodeIfPresent(Bool.self, forKey: .shuffleEnabled) ?? false
        repeatMode = try c.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .off
        currentIndex = try? c.decodeIfPresent(Int.self, forKey: .currentIndex)
        currentItem = try? c.decodeIfPresent(QueueItem.self, forKey: .currentItem)
        nextItem = try? c.decodeIfPresent(QueueItem.self, forKey: .nextItem)
        elapsedTime = (try? c.decodeIfPresent(Double.self, forKey: .elapsedTime)) ?? 0
        elapsedTimeLastUpdated = try? c.decodeIfPresent(Double.self, forKey: .elapsedTimeLastUpdated)
        playbackSpeed = (try? c.decodeIfPresent(Double.self, forKey: .playbackSpeed)) ?? 1
        itemCount = (try? c.decodeIfPresent(Int.self, forKey: .itemCount)) ?? 0
    }

    /// The position in seconds at the given moment, interpolated while playing.
    public func position(at date: Date = .now) -> Double {
        guard state == .playing, let updated = elapsedTimeLastUpdated else { return elapsedTime }
        let drift = max(0, date.timeIntervalSince1970 - updated) * playbackSpeed
        let position = elapsedTime + drift
        if let duration = currentItem?.duration, duration > 0 { return min(position, duration) }
        return position
    }

    /// A copy with a new position, for queue_time_updated events.
    public func withElapsedTime(_ seconds: Double, at date: Date = .now) -> PlayerQueue {
        PlayerQueue(copying: self, elapsedTime: seconds, lastUpdated: date.timeIntervalSince1970)
    }

    private init(copying other: PlayerQueue, elapsedTime: Double, lastUpdated: Double) {
        queueId = other.queueId
        displayName = other.displayName
        available = other.available
        active = other.active
        state = other.state
        shuffleEnabled = other.shuffleEnabled
        repeatMode = other.repeatMode
        currentIndex = other.currentIndex
        currentItem = other.currentItem
        nextItem = other.nextItem
        self.elapsedTime = elapsedTime
        elapsedTimeLastUpdated = lastUpdated
        playbackSpeed = other.playbackSpeed
        itemCount = other.itemCount
    }
}

/// Results of a global search, grouped by kind.
public struct SearchResults: Codable, Sendable, Hashable {
    public let artists: [MediaItem]
    public let albums: [MediaItem]
    public let tracks: [MediaItem]
    public let playlists: [MediaItem]
    public let radio: [MediaItem]
    public let audiobooks: [MediaItem]
    public let podcasts: [MediaItem]

    enum CodingKeys: String, CodingKey {
        case artists, albums, tracks, playlists, radio, audiobooks, podcasts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func list(_ key: CodingKeys) -> [MediaItem] {
            (try? c.decodeIfPresent([LossyItem].self, forKey: key))?.compactMap(\.item) ?? []
        }
        artists = list(.artists)
        albums = list(.albums)
        tracks = list(.tracks)
        playlists = list(.playlists)
        radio = list(.radio)
        audiobooks = list(.audiobooks)
        podcasts = list(.podcasts)
    }

    private init(_ lists: [[MediaItem]]) {
        artists = lists[0]
        albums = lists[1]
        tracks = lists[2]
        playlists = lists[3]
        radio = lists[4]
        audiobooks = lists[5]
        podcasts = lists[6]
    }

    /// The same results with library items ahead of streaming results, otherwise in server order.
    public func libraryFirst() -> SearchResults {
        func sorted(_ items: [MediaItem]) -> [MediaItem] {
            items.filter(\.isInLibrary) + items.filter { !$0.isInLibrary }
        }
        return SearchResults([artists, albums, tracks, playlists, radio, audiobooks, podcasts].map(sorted))
    }

    /// Whether nothing was found.
    public var isEmpty: Bool {
        artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty
            && radio.isEmpty && audiobooks.isEmpty && podcasts.isEmpty
    }
}

/// Decodes a list element, dropping it instead of failing the whole list.
/// One element of a list that is skipped instead of failing the whole list.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

struct LossyItem: Decodable {
    let item: MediaItem?
    init(from decoder: Decoder) throws {
        item = try? MediaItem(from: decoder)
    }
}

extension KeyedDecodingContainer {
    /// Item ids are strings, but some providers send numbers.
    func decodeLenientString(forKey key: Key) throws -> String {
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        return try decode(String.self, forKey: key)
    }
}

/// Where an item comes from: one entry per provider that has it.
public struct ProviderMapping: Codable, Sendable, Hashable {
    public let itemId: String
    public let providerDomain: String
    public let providerInstance: String
    public let available: Bool
    /// Where the provider fetches the audio, such as a podcast's file at its publisher.
    public let url: String?

    enum CodingKeys: String, CodingKey {
        case itemId = "item_id", providerDomain = "provider_domain", providerInstance = "provider_instance", available, url
    }

    public init(itemId: String, providerDomain: String, providerInstance: String, available: Bool = true, url: String? = nil) {
        self.itemId = itemId
        self.providerDomain = providerDomain
        self.providerInstance = providerInstance
        self.available = available
        self.url = url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        itemId = try c.decodeLenientString(forKey: .itemId)
        providerDomain = try c.decode(String.self, forKey: .providerDomain)
        providerInstance = try c.decodeIfPresent(String.self, forKey: .providerInstance) ?? providerDomain
        available = (try? c.decodeIfPresent(Bool.self, forKey: .available)) ?? true
        url = (try? c.decodeIfPresent(String.self, forKey: .url)).flatMap { $0?.isEmpty == false ? $0 : nil }
    }
}

/// A chapter of an audiobook or episode, in seconds from the start.
public struct Chapter: Codable, Sendable, Hashable, Identifiable {
    public let position: Int
    public let name: String
    public let start: Double
    public let end: Double?
    /// A picture for the chapter, shown in place of the cover while it plays.
    public var image: String?
    /// A web page the chapter points to.
    public var url: String?

    public var id: Int { position }

    public init(position: Int, name: String, start: Double, end: Double?, image: String? = nil, url: String? = nil) {
        self.position = position
        self.name = name
        self.start = start
        self.end = end
        self.image = image
        self.url = url
    }
}

/// A web link the server knows for an item, such as an episode's show notes page.
public struct ItemLink: Codable, Sendable, Hashable {
    public let type: String
    public let url: String

    public init(type: String, url: String) {
        self.type = type
        self.url = url
    }

    /// The type of a link to an episode's chapters file, which is loaded rather than shown.
    public static let chapters = "chapters"
    /// A transcript link's type: this prefix, then the file's media type.
    public static let transcriptPrefix = "transcript:"
}

/// The descriptive part of an item's metadata.
public struct ItemDetails: Codable, Sendable, Hashable {
    public var description: String?
    public var genres: [String]
    public var chapters: [Chapter]
    public var links: [ItemLink]
    public var releaseDate: String?
    /// Size of the file or files on the server.
    public var bytes: Int64?
    /// When the item came into the library.
    public var added: Date?
    /// How often the server counted it as played, and when last; Plex keeps this for every player.
    public var plays: Int?
    public var lastPlayed: Date?
    /// How many tracks an album or playlist holds, where the server says so.
    public var tracks: Int?
    /// Decibels that bring a track, or its whole album, to an even loudness, as the server measured them.
    public var gain: Double?
    public var albumGain: Double?
    /// The listener's own rating from 0 to 10, two points per star.
    public var rating: Double?
    /// How many listeners elsewhere know the track, as Plex takes it from Last.fm.
    public var popularity: Int?
    /// Show notes with their markup, where the plain description loses headings and links.
    public var notes: String?
    /// The language as the server names it, such as German or de.
    public var language: String?

    enum CodingKeys: String, CodingKey {
        case description, genres, chapters, links, releaseDate = "release_date", bytes, added, plays, lastPlayed = "last_played", tracks
        case gain, albumGain = "album_gain", rating, popularity, notes, language
    }

    public init(
        description: String? = nil, genres: [String] = [], chapters: [Chapter] = [], links: [ItemLink] = [], releaseDate: String? = nil,
        bytes: Int64? = nil, added: Date? = nil, plays: Int? = nil, lastPlayed: Date? = nil, tracks: Int? = nil,
        gain: Double? = nil, albumGain: Double? = nil, rating: Double? = nil, popularity: Int? = nil, notes: String? = nil,
        language: String? = nil
    ) {
        self.description = description
        self.genres = genres
        self.chapters = chapters
        self.links = links
        self.releaseDate = releaseDate
        self.bytes = bytes
        self.added = added
        self.plays = plays
        self.lastPlayed = lastPlayed
        self.tracks = tracks
        self.gain = gain
        self.albumGain = albumGain
        self.rating = rating
        self.popularity = popularity
        self.notes = notes
        self.language = language
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = (try? c.decodeIfPresent(String.self, forKey: .description)).flatMap { $0?.isEmpty == false ? $0 : nil }
        genres = (try? c.decodeIfPresent([String].self, forKey: .genres)) ?? []
        chapters = ((try? c.decodeIfPresent([Lossy<Chapter>].self, forKey: .chapters)) ?? nil)?.compactMap(\.value) ?? []
        links = ((try? c.decodeIfPresent([Lossy<ItemLink>].self, forKey: .links)) ?? nil)?.compactMap(\.value) ?? []
        releaseDate = try? c.decodeIfPresent(String.self, forKey: .releaseDate)
        bytes = (try? c.decodeIfPresent(Int64.self, forKey: .bytes)) ?? nil
        added = (try? c.decodeIfPresent(Date.self, forKey: .added)) ?? nil
        plays = (try? c.decodeIfPresent(Int.self, forKey: .plays)) ?? nil
        lastPlayed = (try? c.decodeIfPresent(Date.self, forKey: .lastPlayed)) ?? nil
        tracks = (try? c.decodeIfPresent(Int.self, forKey: .tracks)) ?? nil
        gain = (try? c.decodeIfPresent(Double.self, forKey: .gain)) ?? nil
        albumGain = (try? c.decodeIfPresent(Double.self, forKey: .albumGain)) ?? nil
        rating = (try? c.decodeIfPresent(Double.self, forKey: .rating)) ?? nil
        popularity = (try? c.decodeIfPresent(Int.self, forKey: .popularity)) ?? nil
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? nil
        language = ((try? c.decodeIfPresent(String.self, forKey: .language)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
    }
}
