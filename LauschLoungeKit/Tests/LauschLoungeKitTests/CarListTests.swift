import Testing
@testable import LauschLoungeKit

struct CarListTests {
    @Test func aShortListShowsWhole() {
        #expect(CarList.window(count: 5, current: 4, limit: 12) == 0..<5)
        #expect(CarList.window(count: 0, current: nil, limit: 12) == 0..<0)
    }

    // Kapitel 20 von 40 läuft: Die Liste beginnt beim Kapitel davor.
    @Test func aLongListStartsJustBeforeTheCurrentRow() {
        #expect(CarList.window(count: 40, current: 19, limit: 12) == 18..<30)
        #expect(CarList.window(count: 40, current: nil, limit: 12) == 0..<12)
        #expect(CarList.window(count: 40, current: 39, limit: 12) == 28..<40)
    }

    @Test func joinedKeepsEachItemOnce() {
        func item(_ id: String) -> MediaItem { MediaItem(itemId: id, provider: "abs", name: id, uri: "abs://\(id)", mediaType: .audiobook) }
        let all = CarList.joined([item("a"), item("b")], [item("b"), item("c"), item("d")], limit: 3)
        #expect(all.map(\.itemId) == ["a", "b", "c"])
    }
}
