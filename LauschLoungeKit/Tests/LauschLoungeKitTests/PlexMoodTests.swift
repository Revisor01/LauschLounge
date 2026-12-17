import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Plex: Stimmungen und Genres")
struct PlexMoodTests {
    let client = PlexMusicClient(base: URL(string: "http://192.0.2.10:32400")!, token: "tok-1", clientId: "c")

    // Form wie /library/sections/4/mood?type=10 am 13.12.2026 gegen den eigenen Server.
    @Test func readsTagLists() throws {
        let data = Data(#"{"MediaContainer":{"Directory":[{"fastKey":"/library/sections/4/all?mood=32453","key":"32453","title":"Acerbic"},{"key":30921,"title":"Energetic"},{"title":"ohne Schlüssel"}]}}"#.utf8)
        #expect(try Plex.tags(from: data) == [Plex.Tag(key: "32453", title: "Acerbic"), Plex.Tag(key: "30921", title: "Energetic")])
    }

    // Komma heißt bei Plex „oder“: 526 Titel für Energetic oder Uplifting, gemessen am 13.12.2026.
    @Test func asksForTracksOfAnyMoodInRandomOrder() throws {
        let request = try #require(client.moodTracksRequest(section: "4", moods: ["30921", "32340"], genre: "77", size: 50))
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/library/sections/4/all?genre=77&includeElements=Stream&mood=30921,32340&sort=random&type=10&X-Plex-Container-Start=0&X-Plex-Container-Size=50")
        let anyGenre = try #require(client.moodTracksRequest(section: "4", moods: ["1"], genre: nil, size: 10))
        #expect(anyGenre.url?.query?.contains("genre") == false)
    }

    @Test func tagListRequestsAskForTracks() throws {
        #expect(client.tagsRequest(section: "4", kind: .mood)?.url?.absoluteString == "http://192.0.2.10:32400/library/sections/4/mood?type=10")
        #expect(client.tagsRequest(section: "4", kind: .genre)?.url?.absoluteString == "http://192.0.2.10:32400/library/sections/4/genre?type=10")
    }

    // Am 13.12.2026 gegen den eigenen Server: 28 Titel von Otis Redding (R&B) nach a-ha (Pop/Rock); unter /library/metadata gibt es den Weg nicht (404).
    @Test func asksTheSectionForASonicPath() throws {
        let request = try #require(client.sonicPathRequest(section: "4", from: "10942", to: "20585"))
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/library/sections/4/computePath?endID=20585&startID=10942")
    }
}
