import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Transkript")
struct TranscriptTests {
    @Test func readsWebVTTWithSpeakers() {
        let vtt = """
        WEBVTT

        1
        00:00:01.000 --> 00:00:04.500 align:start
        <v Anna>Hallo und willkommen.</v>

        00:01:02.250 --> 00:01:05.000
        <v Ben>Heute geht es um Lampen.
        """
        let transcript = Transcript.parse(Data(vtt.utf8), type: "text/vtt")
        #expect(transcript.cues.count == 2)
        #expect(transcript.cues[0].speaker == "Anna")
        #expect(transcript.cues[0].text == "Hallo und willkommen.")
        #expect(transcript.cues[1].start == 62.25)
        #expect(transcript.cue(at: 63)?.speaker == "Ben")
        #expect(transcript.cue(at: 0.5) == nil)
        #expect(transcript.isTimed)
    }

    @Test func readsSubRipWithCommas() {
        let srt = "1\r\n00:00:02,500 --> 00:00:03,000\r\nEins.\r\n\r\n2\r\n00:00:04,000 --> 00:00:05,000\r\nZwei."
        let transcript = Transcript.parse(Data(srt.utf8), type: "application/x-subrip")
        #expect(transcript.cues.map(\.start) == [2.5])
        #expect(transcript.cues.first?.text == "Eins. Zwei.")
    }

    @Test func joinsWordsOfOneSpeakerIntoPassages() {
        let json = #"{"version":"1.0.0","segments":[{"speaker":"A","startTime":0,"endTime":0.4,"body":"Guten"},{"speaker":"A","startTime":0.4,"endTime":0.9,"body":"Tag."},{"speaker":"B","startTime":1,"endTime":2,"body":"Hallo."}]}"#
        let transcript = Transcript.parse(Data(json.utf8), type: "application/json")
        #expect(transcript.cues.map(\.text) == ["Guten Tag.", "Hallo."])
        #expect(transcript.cues.first?.end == 0.9)
    }

    @Test func htmlAndTextBecomeParagraphs() {
        let html = "<p>Erster Absatz.</p>\n\n<p>Zweiter</p>"
        let transcript = Transcript.parse(Data(html.utf8), type: "text/html")
        #expect(transcript.isTimed == false)
        #expect(transcript.cues.isEmpty == false)
    }

    @Test func clockForms() {
        #expect(Transcript.clock("01:02:03.5") == 3_723.5)
        #expect(Transcript.clock(" 02:03,25 ") == 123.25)
        #expect(Transcript.clock("x") == nil)
    }

    @Test func feedOffersTheTimedTranscript() throws {
        let rss = """
        <?xml version="1.0"?>
        <rss version="2.0" xmlns:podcast="https://podcastindex.org/namespace/1.0">
        <channel><title>T</title>
        <item><title>F</title><guid>g1</guid>
        <enclosure url="https://x.example/a.mp3" type="audio/mpeg" length="1"/>
        <podcast:transcript url="https://x.example/a.html" type="text/html"/>
        <podcast:transcript url="https://x.example/a.vtt" type="text/vtt"/>
        <podcast:transcript url="https://x.example/a.srt" type="application/x-subrip"/>
        </item></channel></rss>
        """
        let feed = try PodcastFeed.parse(Data(rss.utf8))
        let episode = try #require(feed.episodes.first)
        #expect(episode.transcript?.url.absoluteString == "https://x.example/a.vtt")
        let item = PodcastSubscription(feed: URL(string: "https://x.example/feed")!).mediaItem(for: episode)
        #expect(item.transcriptLink?.type == "text/vtt")
    }

    // Podigee schickt eine bloße Liste mit start, end und text statt segments mit startTime und body; vorher blieb das Transkript leer.
    @Test func bareListWithStartAndText() {
        let json = """
        [{"start": 6.86, "end": 8.735, "text": ""},
         {"start": 8.99, "end": 12.11, "text": "Die großen Angriffe kommen immer dann."},
         {"start": 12.99, "end": 13.99, "text": "Es war Freitagmorgen."}]
        """
        let transcript = Transcript.parse(Data(json.utf8), type: "application/json")
        #expect(transcript.isTimed)
        #expect(transcript.cues.first?.start == 8.99)
        #expect(transcript.cues.map(\.text).joined(separator: " ") == "Die großen Angriffe kommen immer dann. Es war Freitagmorgen.")
    }
}
