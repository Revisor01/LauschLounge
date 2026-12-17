import Foundation
import Testing
@testable import LauschLoungeKit

struct AutoplayTests {
    private func track(_ id: String, _ name: String, artist: String, album: String) -> MediaItem {
        MediaItem(
            itemId: id, provider: "plex", name: name, uri: "plex://track/\(id)", mediaType: .track,
            artists: [ItemReference(itemId: artist, provider: "plex", name: artist, uri: "plex://artist/\(artist)", mediaType: .artist)],
            album: ItemReference(itemId: album, provider: "plex", name: album, uri: "plex://album/\(album)", mediaType: .album)
        )
    }

    // Aus dem Album, das gerade endet, kommt nichts nach, sonst klingt es nach Wiederholung.
    @Test func skipsTheSeedAlbumAndWhatIsQueued() {
        let seed = track("1", "Seed", artist: "A", album: "x")
        let candidates = [
            track("2", "Same Album", artist: "A", album: "x"),
            track("3", "Queued", artist: "B", album: "y"),
            track("4", "Fresh", artist: "C", album: "z"),
        ]
        let picked = Autoplay.pick(candidates, after: seed, excluding: ["plex://track/3"])
        #expect(picked.map(\.uri) == ["plex://track/4"])
    }

    // Die Bibliothek hat Titel doppelt (gleicher Name, anderer Schlüssel); nur einer kommt in die Schlange.
    @Test func sameNameAndArtistOnlyOnce() {
        let seed = track("1", "Seed", artist: "A", album: "x")
        let candidates = [
            track("2", "Stille Nacht", artist: "B", album: "y"),
            track("3", "stille nacht", artist: "B", album: "w"),
        ]
        #expect(Autoplay.pick(candidates, after: seed, excluding: []).map(\.uri) == ["plex://track/2"])
    }

    @Test func atMostTwoPerArtistAndTheLimit() {
        let seed = track("1", "Seed", artist: "A", album: "x")
        let candidates = (2...20).map { track("\($0)", "T\($0)", artist: $0 <= 5 ? "B" : "C\($0)", album: "y\($0)") }
        let picked = Autoplay.pick(candidates, after: seed, excluding: [], limit: 5)
        #expect(picked.map(\.uri) == ["plex://track/2", "plex://track/3", "plex://track/6", "plex://track/7", "plex://track/8"])
    }

    @Test func similarTracksAskForNearestWithinDistance() throws {
        let client = PlexMusicClient(base: URL(string: "http://192.0.2.10:32400")!, token: "tok-1", clientId: "c")
        let seed = track("105770", "Seed", artist: "A", album: "x")
        let request = try #require(client.similarRequest(to: seed))
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/library/metadata/105770/nearest?limit=30&maxDistance=0.4")
    }
}
