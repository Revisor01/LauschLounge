import Foundation
import Testing
@testable import LauschLoungeKit

struct PlayingOriginTests {
    private func item(_ type: MediaType, album: ItemReference? = nil) -> MediaItem {
        MediaItem(itemId: "1", provider: "plex", name: "Stück", uri: "plex://\(type.rawValue)/1", mediaType: type, album: album)
    }

    private let album = MediaItem(itemId: "a", provider: "plex", name: "Album", uri: "plex://album/a", mediaType: .album)
    private let playlist = MediaItem(itemId: "p", provider: "plex", name: "Liste", uri: "plex://playlist/p", mediaType: .playlist)

    // Ein Titel führt zu seinem Album, auch wenn er aus einer Playlist gestartet wurde.
    @Test func aTrackLeadsToItsAlbum() {
        let reference = ItemReference(itemId: "a", provider: "plex", name: "Album", uri: "plex://album/a", mediaType: .album)
        #expect(PlayingOrigin.of(item(.track, album: reference), collection: playlist) == .album(MediaItem(reference: reference, as: .album)))
    }

    // Kennt der Titel sein Album nicht, gilt das Album, aus dem er gestartet wurde.
    @Test func withoutAReferenceTheStartedAlbumCounts() {
        #expect(PlayingOrigin.of(item(.track), collection: album) == .album(album))
        #expect(PlayingOrigin.of(item(.track), collection: playlist) == nil)
    }

    @Test func anEpisodeLeadsToItsPodcast() {
        #expect(PlayingOrigin.of(item(.podcastEpisode), collection: nil) == .podcast)
    }

    @Test func aBookLeadsToItsOwnPage() {
        let book = item(.audiobook)
        #expect(PlayingOrigin.of(book, collection: nil) == .book(book))
    }

    // Ein Sender hat keine Seite.
    @Test func aStationLeadsNowhere() {
        #expect(PlayingOrigin.of(item(.radio), collection: nil) == nil)
    }

    // Aus dem Verlauf öffnet ein Titel sein Album, alles andere die eigene Seite.
    @Test func historyOpensTheItemsPage() {
        let reference = ItemReference(itemId: "a", provider: "plex", name: "Album", uri: "plex://album/a", mediaType: .album)
        #expect(ItemPage.of(item(.track, album: reference)) == MediaItem(reference: reference, as: .album))
        #expect(ItemPage.of(item(.track)) == nil)
        #expect(ItemPage.of(item(.podcastEpisode)) == item(.podcastEpisode))
        #expect(ItemPage.of(item(.audiobook)) == item(.audiobook))
        #expect(ItemPage.of(item(.radio)) == item(.radio))
        #expect(ItemPage.of(item(.folder)) == nil)
    }
}
