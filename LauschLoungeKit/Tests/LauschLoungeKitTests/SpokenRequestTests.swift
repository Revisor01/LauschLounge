import Testing
@testable import LauschLoungeKit

@Suite("Siri")
struct SpokenRequestTests {
    private func item(_ name: String, _ type: MediaType, artist: String? = nil, author: String? = nil, uri: String? = nil) -> MediaItem {
        MediaItem(
            itemId: name, provider: "x", name: name, uri: uri ?? "x://\(type.rawValue)/\(name)", mediaType: type,
            artists: artist.map { [ItemReference(itemId: $0, provider: "x", name: $0, mediaType: .artist)] } ?? [],
            authors: author.map { [$0] } ?? []
        )
    }

    @Test func nothingNamedPlaysTheFirstSuggestion() {
        let suggestions = [item("Love", .album), item("Die Verwandlung", .audiobook)]
        #expect(SpokenRequest().pick(from: suggestions).map(\.name) == ["Love"])
        // „Spiel ein Hörbuch“: die erste Vorgabe passender Art, nicht das Album davor.
        #expect(SpokenRequest(kind: .audiobook).pick(from: suggestions).map(\.name) == ["Die Verwandlung"])
        #expect(SpokenRequest(kind: .radio).pick(from: suggestions).isEmpty)
    }

    @Test func blankWordsCountAsNothingNamed() {
        let request = SpokenRequest(kind: .any, name: "  ", artist: "")
        #expect(request.name == nil)
        #expect(request.artist == nil)
        #expect(request.searchText == nil)
    }

    @Test func anArtistMayComeAsTheName() {
        // „Spiel Forget the Whale“: Siri nennt die Art Künstler:in, legt den Namen aber als Titel ab.
        let request = SpokenRequest(kind: .artist, name: "Forget the Whale")
        #expect(request.artist == "Forget the Whale")
        #expect(request.name == nil)
        #expect(SpokenRequest(kind: .song, name: "Giants").name == "Giants")
    }

    @Test func onlyABareRequestResumes() {
        #expect(SpokenRequest().resumes == true)
        #expect(SpokenRequest(kind: .audiobook).resumes == false)
        #expect(SpokenRequest(name: "Giants").resumes == false)
        #expect(SpokenRequest(artist: "Forget the Whale").resumes == false)
    }

    @Test func aNameAtTheStartBeatsOneInside() {
        let found = [item("Märchen aus aller Welt", .audiobook), item("Ausgewählte Märchen", .audiobook)]
        #expect(SpokenRequest(name: "ausgewählte märchen").pick(from: found).map(\.name) == ["Ausgewählte Märchen"])
        // Siri schreibt Umlaute mal so, mal so aus.
        #expect(SpokenRequest(name: "Ausgewaehlte Maerchen").pick(from: found).map(\.name) == ["Ausgewählte Märchen"])
    }

    @Test func theKindAskedForWins() {
        let found = [item("Alice", .album), item("Alice im Wunderland", .audiobook)]
        #expect(SpokenRequest(kind: .audiobook, name: "Alice").pick(from: found).map(\.name) == ["Alice im Wunderland"])
        #expect(SpokenRequest(kind: .album, name: "Alice").pick(from: found).map(\.name) == ["Alice"])
    }

    @Test func withoutAKindABookComesBeforeATrackOfTheSameName() {
        let found = [item("Giants", .track), item("Giants", .audiobook)]
        #expect(SpokenRequest(name: "Giants").pick(from: found).map(\.mediaType) == [.audiobook])
    }

    @Test func anArtistPlaysAllTheirTracksOnce() {
        let found = [
            item("Giants", .track, artist: "Forget the Whale"),
            item("Suburban Outlaw", .track, artist: "Forget the Whale"),
            item("Giants", .track, artist: "Forget the Whale"),
            item("Love", .track, artist: "Jemand anderes"),
        ]
        let row = SpokenRequest(kind: .artist, artist: "forget the whale").pick(from: found)
        #expect(row.map(\.name) == ["Giants", "Suburban Outlaw"])
        #expect(SpokenRequest(kind: .artist, artist: "forget the whale").pick(from: found, limit: 1).count == 1)
    }

    @Test func theArtistNarrowsTheName() {
        let found = [item("Giants", .track, artist: "Jemand anderes", uri: "x://1"), item("Giants", .track, artist: "Forget the Whale", uri: "x://2")]
        #expect(SpokenRequest(kind: .song, name: "Giants", artist: "Forget the Whale").pick(from: found).map(\.artists.first?.name) == ["Forget the Whale"])
        // Das Buch nennt den Autor, nicht eine Künstlerin.
        let books = [item("Die Verwandlung", .audiobook, author: "Franz Kafka")]
        #expect(SpokenRequest(kind: .audiobook, name: "Verwandlung", artist: "Kafka").pick(from: books).count == 1)
    }

    @Test func anArtistMatchingNothingIsLeftOut() {
        // Siri hört Namen manchmal falsch; dann zählt der Titel allein.
        let found = [item("Giants", .track, artist: "Forget the Whale")]
        #expect(SpokenRequest(kind: .song, name: "Giants", artist: "Vergessener Wal").pick(from: found).map(\.name) == ["Giants"])
    }

    @Test func aNameFoundNowhereGivesNothing() {
        let found = [item("Love", .album), item("Die Verwandlung", .audiobook)]
        #expect(SpokenRequest(name: "Sherlock Holmes").pick(from: found).isEmpty)
    }

    @Test func wordsSpreadOverTitleAndArtistStillFind() {
        let found = [item("Giants", .track, artist: "Forget the Whale")]
        #expect(SpokenRequest(name: "Giants Forget the Whale").pick(from: found).map(\.name) == ["Giants"])
    }
}
