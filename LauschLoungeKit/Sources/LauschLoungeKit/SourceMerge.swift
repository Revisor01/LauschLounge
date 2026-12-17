import Foundation

/// The same artist, album or track from several servers as one entry that names every server it is on.
public enum SourceMerge {
    /// Keeps the order of first appearance; the first copy stays the one that plays.
    public static func combined(_ items: [MediaItem]) -> [MediaItem] {
        var order: [String] = []
        var byKey: [String: MediaItem] = [:]
        for item in items {
            let key = key(item)
            guard var first = byKey[key] else {
                byKey[key] = item
                order.append(key)
                continue
            }
            let known = mappings(of: first)
            first.providerMappings = known + mappings(of: item).filter { new in
                !known.contains { $0.providerDomain == new.providerDomain && $0.itemId == new.itemId }
            }
            byKey[key] = first
        }
        return order.compactMap { byKey[$0] }
    }

    static func key(_ item: MediaItem) -> String {
        let name = SearchQuery.fold(item.name)
        let artist = item.artists.first.map { SearchQuery.fold($0.name) } ?? ""
        switch item.mediaType {
        case .artist: return "artist|\(name)"
        case .album: return "album|\(name)|\(artist)"
        case .track: return "track|\(name)|\(artist)|\(item.album.map { SearchQuery.fold($0.name) } ?? "")"
        // Playlists and the rest are each server's own.
        default: return "item|\(item.uri)"
        }
    }

    private static func mappings(of item: MediaItem) -> [ProviderMapping] {
        item.providerMappings.isEmpty
            ? [ProviderMapping(itemId: item.itemId, providerDomain: item.provider, providerInstance: item.provider)]
            : item.providerMappings
    }
}
