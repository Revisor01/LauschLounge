import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Sprecher im Transkript")
struct TranscriptSpeakerTests {
    @Test func numberedPlaceholdersAreNoNames() {
        for label in ["Speaker 0", "SPEAKER_01", "speaker-2", "Sprecher 1", "Track 2", "spk_0", "S1", "Unknown"] {
            #expect(Transcript.Cue(start: 0, end: nil, speaker: label, text: "x").shownSpeaker == nil, "\(label)")
        }
    }

    @Test func realNamesStay() {
        #expect(Transcript.Cue(start: 0, end: nil, speaker: "Ulf Buermeyer", text: "x").shownSpeaker == "Ulf Buermeyer")
        #expect(Transcript.Cue(start: 0, end: nil, speaker: "Philipp", text: "x").shownSpeaker == "Philipp")
    }

    // Manche Dienste schreiben den Platzhalter vor den Text statt in ein eigenes Feld.
    @Test func placeholderBeforeTheTextGoes() {
        let vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nSpeaker 0: Herzlich willkommen.\n\n00:00:03.000 --> 00:00:05.000\nSPEAKER_01: Danke.\n"
        let transcript = Transcript.parse(Data(vtt.utf8), type: "text/vtt")
        // Der Platzhalter wird zum Sprecher, so trennt der Wechsel die Abschnitte weiter.
        #expect(transcript.cues.map(\.text) == ["Herzlich willkommen.", "Danke."])
        #expect(transcript.cues.map(\.speaker) == ["Speaker 0", "SPEAKER_01"])
        #expect(transcript.cues.map(\.shownSpeaker) == [nil, nil])
        let plain = Transcript.parse(Data("Speaker 0: Hallo zusammen.\n\nAnna: Moin.".utf8), type: "text/plain")
        #expect(plain.cues.map(\.text) == ["Hallo zusammen.", "Anna: Moin."])
    }
}
