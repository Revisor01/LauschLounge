import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Songtexte")
struct LyricsTests {
    @Test func readsLRCWithTagsRepeatsAndOffset() {
        let lrc = """
        [au:John Lennon, Paul McCartney]
        [by:Lyrics © Verlag]
        [offset:500]

        [00:05.07]Yesterday
        [00:08.15][01:10.00]All my troubles
        [00:22.16]
        [00:23.00]Suddenly
        """
        let words = Transcript.lrc(lrc)
        #expect(words.cues.map(\.text) == ["Yesterday", "All my troubles", "Suddenly", "All my troubles"])
        #expect(words.cues.first?.start == 4.57)
        #expect(words.cues.last?.start == 69.5)
        #expect(words.cue(at: 10)?.text == "All my troubles")
        #expect(words.isTimed)
    }

    @Test func lrcWithoutStampsStaysReadable() {
        let words = Transcript.lrc("[ar:Someone]\nEine Zeile\nNoch eine")
        #expect(words.cues.map(\.text) == ["Eine Zeile", "Noch eine"])
        #expect(words.isTimed == false)
    }

    @Test func lrclibPrefersSyncedAndKnowsInstrumentals() {
        let synced = #"{"instrumental":false,"plainLyrics":"a\nb","syncedLyrics":"[00:01.00] Is this the real life?"}"#
        #expect(LRCLib.parse(Data(synced.utf8))?.cues.first?.text == "Is this the real life?")
        let plain = #"{"instrumental":false,"plainLyrics":"a\n\nb","syncedLyrics":null}"#
        #expect(LRCLib.parse(Data(plain.utf8))?.cues.map(\.text) == ["a", "b"])
        let none = #"{"instrumental":true,"plainLyrics":null,"syncedLyrics":null}"#
        #expect(LRCLib.parse(Data(none.utf8))?.cues.isEmpty == true)
        #expect(LRCLib.parse(Data("{}".utf8)) == nil)
    }

    @Test func lrclibAsksWithRoundedDuration() throws {
        let request = try #require(LRCLib.request(artist: "Queen", title: "Bohemian Rhapsody", album: "", duration: 354.6))
        #expect(request.url?.absoluteString == "https://lrclib.net/api/get?artist_name=Queen&track_name=Bohemian%20Rhapsody&duration=355")
    }

    @Test func plexListsTheLyricsStream() throws {
        let json = """
        {"MediaContainer":{"Metadata":[{"Media":[{"Part":[{"Stream":[
          {"streamType":2,"key":"/x"},
          {"streamType":4,"key":"/library/streams/9","format":"txt"},
          {"streamType":4,"key":"/library/streams/246671","codec":"lrc","format":"lrc"}
        ]}]}]}]}}
        """
        let stream = try #require(Plex.lyricsKey(from: Data(json.utf8)))
        #expect(stream.key == "/library/streams/246671")
        #expect(stream.format == "lrc")
        #expect(Plex.lyricsKey(from: Data(#"{"MediaContainer":{"Metadata":[{}]}}"#.utf8)) == nil)
    }
}
