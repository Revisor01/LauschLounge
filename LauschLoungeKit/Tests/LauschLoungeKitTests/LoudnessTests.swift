import Foundation
import Testing
@testable import LauschLoungeKit

// Stream-Felder wie am 05.12.2026 vom Plex-Server mit includeElements=Stream geliefert.
@Suite("Loudness")
struct LoudnessTests {
    @Test func plexTracksCarryTheirGain() throws {
        let json = """
        {"MediaContainer": {"Metadata": [
            {"ratingKey": "1", "type": "track", "title": "Gemessen", "Media": [{"Part": [{"key": "/library/parts/1/file.m4a", "size": 14171359,
                "Stream": [{"streamType": 2, "gain": "-2.14", "albumGain": "-3.5", "peak": "0.98"}]}]}]},
            {"ratingKey": "2", "type": "track", "title": "Ohne Messung", "Media": [{"Part": [{"key": "/library/parts/2/file.mp3"}]}]},
            {"ratingKey": "3", "type": "track", "title": "Kaputt", "Media": [{"Part": [{"key": "/x", "Stream": [{"streamType": 2, "gain": "laut"}]}]}]}
        ]}}
        """
        let items = try Plex.page(from: Data(json.utf8)).items
        #expect(items[0].details.gain == -2.14)
        #expect(items[0].details.albumGain == -3.5)
        #expect(items[0].details.bytes == 14171359)
        #expect(items[1].details.gain == nil)
        #expect(items[2].details.gain == nil)
        #expect(items[2].name == "Kaputt")
        let stored = try JSONDecoder().decode(ItemDetails.self, from: JSONEncoder().encode(items[0].details))
        #expect(stored.gain == -2.14)
        #expect(stored.albumGain == -3.5)
    }

    @Test func volumeFollowsTheGain() {
        #expect(abs(Loudness.volume(gain: -6, albumGain: nil, album: false) - 0.501) < 0.001)
        #expect(Loudness.volume(gain: 0, albumGain: nil, album: false) == 1)
        // Lauter als das Original geht nicht, also bleiben leise Titel, wie sie sind.
        #expect(Loudness.volume(gain: 4, albumGain: nil, album: false) == 1)
        #expect(Loudness.volume(gain: nil, albumGain: nil, album: true) == 1)
    }

    @Test func albumsKeepTheirOwnBalance() {
        #expect(abs(Loudness.volume(gain: -2, albumGain: -6, album: true) - 0.501) < 0.001)
        #expect(abs(Loudness.volume(gain: -6, albumGain: -2, album: false) - 0.501) < 0.001)
        #expect(abs(Loudness.volume(gain: -6, albumGain: nil, album: true) - 0.501) < 0.001)
        #expect(abs(Loudness.volume(gain: nil, albumGain: -6, album: false) - 0.501) < 0.001)
    }
}
