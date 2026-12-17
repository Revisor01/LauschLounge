import Testing
@testable import LauschLoungeKit

@Suite("Playlist für heute")
struct DailyPlaylistTests {
    // Die Musik zwischen den Folgen wählt die Person, nicht ein festes „Musik des Tages“.
    @Test func wishCarriesTheChosenMusic() {
        let wish = DailyPlaylist.wish(music: "  ruhiger Jazz \n")
        #expect(wish == "Put together my playlist for today: the podcast episodes I have not heard yet, with music in between that fits this: ruhiger Jazz")
    }

    @Test func withoutAnAnswerClaudePicksFromWhatWasHeard() {
        #expect(DailyPlaylist.wish(music: " ") == "Put together my playlist for today: the podcast episodes I have not heard yet, with music in between that fits what I have been listening to lately.")
    }
}
