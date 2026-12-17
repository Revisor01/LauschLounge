import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Suche")
struct SearchQueryTests {
    private let title = "Bibi Blocksberg und die Weihnachtsmänner"

    @Test func wordsInAnyOrderFind() {
        // Der gemeldete Fall: zwei Wörter, die im Titel nicht nebeneinander stehen.
        #expect(SearchQuery("Bibi weihnachtsmänner").rank(title) == 2)
        #expect(SearchQuery("weihnachtsmänner bibi").rank(title) == 2)
        #expect(SearchQuery("Bibi Blocksberg und die Weihnachtsmänner").rank(title) == 0)
        #expect(SearchQuery("blocksberg").rank(title) == 1)
        #expect(SearchQuery("Bibi Hexe").rank(title) == nil)
    }

    @Test func umlautsTypedAnyWay() {
        #expect(SearchQuery("weihnachtsmaenner").rank(title) != nil)
        #expect(SearchQuery("weihnachtsmanner").rank(title) != nil)
        #expect(SearchQuery("WEIHNACHTSMÄNNER").rank(title) != nil)
        #expect(SearchQuery("Strasse").rank("Die Straße") != nil)
    }

    @Test func punctuationSplitsWords() {
        #expect(SearchQuery("bibi folge 12").rank("Bibi Blocksberg - Folge 12: Die Weihnachtsmänner") == 2)
        #expect(SearchQuery("drei ???").words == ["drei", "???"])
    }

    @Test func wordsMaySpreadOverFields() {
        let query = SearchQuery("kinderlieder zuckowski")
        #expect(query.coversAll(["Weihnachtsbäckerei", "Rolf Zuckowski", "Kinderlieder zum Mitsingen"]))
        #expect(!query.coversAll(["Weihnachtsbäckerei", "Rolf Zuckowski"]))
    }

    @Test func serversGetTheLongestWord() {
        #expect(SearchQuery("Bibi weihnachtsmänner").serverWord == "weihnachtsmänner")
        // Ein Wort allein braucht keinen zweiten Anlauf.
        #expect(SearchQuery("Bibi").serverWord == nil)
        #expect(SearchQuery("  ").isUsable == false)
        #expect(SearchQuery("ab").isUsable)
    }

    @Test func foundItemsAreFilteredByAllWords() {
        let album = ItemReference(itemId: "a", provider: "plex", name: "Weihnachtsmänner", uri: "plex://album/a", mediaType: .album)
        let artist = ItemReference(itemId: "r", provider: "plex", name: "Bibi Blocksberg", uri: "plex://artist/r", mediaType: .artist)
        let hit = MediaItem(itemId: "1", provider: "plex", name: "Teil 1", uri: "plex://track/1", mediaType: .track, artists: [artist], album: album)
        let miss = MediaItem(itemId: "2", provider: "plex", name: "Weihnachtsmänner", uri: "plex://track/2", mediaType: .track)
        #expect(SearchQuery("Bibi weihnachtsmänner").filter([hit, miss]).map(\.itemId) == ["1"])
    }

    @Test func booksFindByScatteredWords() {
        let book = MediaItem(itemId: "b1", provider: "abs", name: title, uri: "abs://b1", mediaType: .audiobook)
        let other = MediaItem(itemId: "b2", provider: "abs", name: "Bibi und Tina", uri: "abs://b2", mediaType: .audiobook)
        #expect(BookSearch.matches("Bibi weihnachtsmänner", in: [other, book], series: []).map(\.itemId) == ["b1"])
        // Ganze Wendung vor verstreuten Wörtern.
        #expect(BookSearch.matches("bibi", in: [book, other], series: []).map(\.itemId) == ["b1", "b2"])
    }
}
