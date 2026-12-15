import Foundation

/// The player's row as it stood when a profile was left, so it waits in the mini player on return.
public struct QueueSnapshot: Codable, Sendable, Equatable {
    public var items: [MediaItem]
    /// The album, playlist or show each item was started from; nil where there was none.
    public var collections: [MediaItem?]
    public var index: Int
    public var position: Double

    public init(items: [MediaItem], collections: [MediaItem?], index: Int, position: Double) {
        self.items = items
        self.collections = collections
        self.index = index
        self.position = position
    }

    /// The snapshot fit to put back, or nil when it points nowhere.
    public var restorable: QueueSnapshot? {
        guard items.indices.contains(index) else { return nil }
        var mended = self
        if collections.count != items.count { mended.collections = Array(repeating: nil, count: items.count) }
        if !position.isFinite || position < 0 || items[index].mediaType == .radio { mended.position = 0 }
        return mended
    }

    /// Die Reihe wird selten gesichert, der Hörstand laufend: Buch und Folge setzen dort fort, wo der Hörstand steht.
    public static func position(of item: MediaItem, kept: Double, known: (MediaItem) -> Double?) -> Double {
        guard item.mediaType == .audiobook || item.mediaType == .podcastEpisode else { return kept }
        guard let state = known(item), state.isFinite, state >= 0 else { return kept }
        return state
    }
}
