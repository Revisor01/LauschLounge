import Testing
@testable import LauschLoungeKit

@Suite("Transkript in Folgen mit eingefügter Werbung")
struct TranscriptShiftTests {
    private func chapter(_ name: String, _ start: Double) -> Chapter {
        Chapter(position: 0, name: name, start: start, end: nil)
    }

    // Lage der Nation 506 am 12.12.2026: Kapiteldatei gegen die ID3-Kapitel der ausgelieferten Werbefassung.
    private var listed: [Chapter] {
        [chapter("Begrüßung", 0), chapter("Historisch: Erstmals Rechtsextreme", 56.169), chapter("Autoindustrie: Welche Zukunft", 2546.13),
         chapter("Autoindustrie: Gedanken zum Investieren", 4137.303), chapter("Geschenktipp: Tickets für Lage", 4417.81),
         chapter("Energie-Gesetze: Bundestag stellt Weichen", 4462.617)]
    }
    private var embedded: [Chapter] {
        [chapter("Begrüßung", 0), chapter("Historisch: Erstmals Rechtsextreme", 56.169), chapter("Autoindustrie: Welche Zukunft", 2641.957),
         chapter("Autoindustrie: Gedanken zum Investieren", 4233.13), chapter("Geschenktipp: Tickets für Lage", 4587.275),
         chapter("Energie-Gesetze: Bundestag stellt Weichen", 4632.082)]
    }

    @Test func shiftsFollowTheInsertedAds() throws {
        let shifts = ChapterMerge.shifts(listed: listed, embedded: embedded)
        #expect(shifts.map(\.from) == [2546.13, 4417.81])
        #expect(shifts.map { ($0.by * 1000).rounded() / 1000 } == [95.827, 169.465])
    }

    @Test func cuesPlayWhereTheAudioHasThem() {
        let transcript = Transcript(cues: [
            .init(start: 10, end: 12, speaker: nil, text: "Begrüßung"),
            .init(start: 2545.6, end: 2550, speaker: nil, text: "Autoindustrie"),
            .init(start: 4500, end: nil, speaker: nil, text: "Energie"),
        ])
        let shifted = transcript.shifted(ChapterMerge.shifts(listed: listed, embedded: embedded))
        let ms = { (time: Double?) in time.map { ($0 * 1000).rounded() / 1000 } }
        #expect(shifted.cues.map { ms($0.start) } == [10, 2641.427, 4669.465])
        #expect(ms(shifted.cues[1].end) == 2645.827)
        #expect(shifted.cues[2].end == nil)
    }

    @Test func withoutAdsNothingMoves() {
        let shifts = ChapterMerge.shifts(listed: listed, embedded: listed)
        #expect(shifts.isEmpty)
        let transcript = Transcript(cues: [.init(start: 3000, end: 3001, speaker: nil, text: "x")])
        #expect(transcript.shifted(shifts) == transcript)
    }
}
