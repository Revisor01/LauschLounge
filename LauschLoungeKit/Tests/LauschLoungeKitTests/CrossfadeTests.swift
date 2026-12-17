import Testing
@testable import LauschLoungeKit

@Suite("Überblenden")
struct CrossfadeTests {
    private func track(_ id: String, album: String?, type: MediaType = .track) -> MediaItem {
        MediaItem(
            itemId: id, provider: "plex", name: id, uri: "plex://track/\(id)", mediaType: type,
            album: album.map { ItemReference(itemId: $0, provider: "plex", name: $0, uri: "plex://album/\($0)", mediaType: .album) }
        )
    }

    @Test func fadesBetweenTracksOfDifferentAlbums() {
        #expect(Crossfade.applies(seconds: 6, current: track("1", album: "a"), next: track("2", album: "b"), duration: 200))
        #expect(Crossfade.applies(seconds: 6, current: track("1", album: nil), next: track("2", album: nil), duration: 200))
    }

    // Ineinander übergehende Alben bleiben lückenlos.
    @Test func keepsAnAlbumWhole() {
        #expect(!Crossfade.applies(seconds: 6, current: track("1", album: "a"), next: track("2", album: "a"), duration: 200))
    }

    @Test func onlyMusicLongEnoughAndSwitchedOn() {
        #expect(!Crossfade.applies(seconds: 0, current: track("1", album: "a"), next: track("2", album: "b"), duration: 200))
        #expect(!Crossfade.applies(seconds: 6, current: track("1", album: "a"), next: track("2", album: nil, type: .podcastEpisode), duration: 200))
        #expect(!Crossfade.applies(seconds: 6, current: track("1", album: "a", type: .audiobook), next: track("2", album: "b"), duration: 200))
        #expect(!Crossfade.applies(seconds: 6, current: track("1", album: "a"), next: track("2", album: "b"), duration: 17))
        #expect(!Crossfade.applies(seconds: 6, current: track("1", album: "a"), next: track("2", album: "b"), duration: nil))
    }

    // Gleiche Leistung: in der Mitte kein Loch, an den Enden ganz aus und ganz an.
    @Test func volumesKeepThePowerEven() {
        #expect(Crossfade.volumes(progress: 0) == (1, 0))
        #expect(Crossfade.volumes(progress: 1).out < 0.0001)
        #expect(Crossfade.volumes(progress: 1).in == 1)
        let middle = Crossfade.volumes(progress: 0.5)
        #expect(abs(middle.out * middle.out + middle.in * middle.in - 1) < 0.0001)
        #expect(Crossfade.volumes(progress: 2) == Crossfade.volumes(progress: 1))
    }
}
