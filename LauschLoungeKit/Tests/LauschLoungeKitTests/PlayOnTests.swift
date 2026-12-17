import Testing
@testable import LauschLoungeKit

@Suite("Folgen und Bücher aneinanderreihen")
struct PlayOnTests {
    private func item(_ id: String) -> MediaItem {
        MediaItem(itemId: id, provider: "feed", name: id, uri: "feed://episode/\(id)", mediaType: .podcastEpisode, providerMappings: [])
    }

    private var list: [MediaItem] { ["a", "b", "c", "d", "e"].map(item) }

    @Test func theRestOfTheListFollowsInItsOrder() {
        #expect(PlayOn.following(item("b"), in: list, isFinished: { _ in false }).map(\.itemId) == ["c", "d", "e"])
    }

    @Test func heardItemsAreSkipped() {
        let heard: Set<String> = ["c", "e"]
        #expect(PlayOn.following(item("a"), in: list, isFinished: { heard.contains($0.itemId) }).map(\.itemId) == ["b", "d"])
    }

    @Test func theLastOrAnUnknownItemHasNoFollowers() {
        #expect(PlayOn.following(item("e"), in: list, isFinished: { _ in false }).isEmpty)
        #expect(PlayOn.following(item("x"), in: list, isFinished: { _ in false }).isEmpty)
    }

    // Lange Sendungen haben Hunderte Folgen; die Reihe bleibt überschaubar.
    @Test func theRowStaysShort() {
        let long = (0..<300).map { item(String($0)) }
        let followers = PlayOn.following(long[0], in: long, isFinished: { _ in false })
        #expect(followers.count == PlayOn.limit)
        #expect(followers.first?.itemId == "1")
    }
}
