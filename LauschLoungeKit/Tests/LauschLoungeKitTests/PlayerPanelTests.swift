import Testing
@testable import LauschLoungeKit

@Suite("Player als Panel im Querformat")
struct PlayerPanelTests {
    @Test func iPadsInLandscapeHaveRoom() {
        // iPad 9,7 Zoll, iPad mini und 13 Zoll quer.
        #expect(PlayerPanel.fits(width: 1024, height: 768))
        #expect(PlayerPanel.fits(width: 1133, height: 744))
        #expect(PlayerPanel.fits(width: 1376, height: 1032))
    }

    @Test func portraitPhonesAndSplitViewKeepTheBar() {
        #expect(!PlayerPanel.fits(width: 768, height: 1024))
        // Größtes iPhone quer und ein iPad in geteilter Ansicht.
        #expect(!PlayerPanel.fits(width: 956, height: 440))
        #expect(!PlayerPanel.fits(width: 694, height: 768))
    }

    @Test func panelNeedsRoomWishAndSomethingPlaying() {
        #expect(PlayerPanel.shows(fits: true, wanted: true, playing: true))
        #expect(!PlayerPanel.shows(fits: true, wanted: false, playing: true))
        #expect(!PlayerPanel.shows(fits: false, wanted: true, playing: true))
        #expect(!PlayerPanel.shows(fits: true, wanted: true, playing: false))
    }
}
