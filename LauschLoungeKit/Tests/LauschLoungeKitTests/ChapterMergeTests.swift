import Foundation
import Testing
@testable import LauschLoungeKit

struct ChapterMergeTests {
    private func chapter(_ position: Int, _ name: String, _ start: Double, image: String? = nil, url: String? = nil) -> Chapter {
        Chapter(position: position, name: name, start: start, end: nil, image: image, url: url)
    }

    // Aufbau wie bei einer Folge vom 03.12.2026: Kapiteldatei mit acht Titeln ohne Bilder, in der MP3 sieben Kapitel, fünf davon mit Bild.
    @Test func picturesFromTheAudioJoinTheListedChapters() {
        let listed = [
            chapter(1, "Begrüßung", 0), chapter(2, "Rente", 93.719), chapter(3, "Geheimdienste", 2118.915),
            chapter(4, "Interview", 2998.172), chapter(5, "Sachsen-Anhalt", 4077.979), chapter(6, "Urteil", 4716.407),
            chapter(7, "Korrektur", 5280.981), chapter(8, "Verabschiedung", 5589.696),
        ]
        let embedded = [
            chapter(1, "Begrüßung", 0), chapter(2, "Rente", 93.719, image: "file:///b.img"),
            chapter(3, "Geheimdienste", 2118.915, image: "file:///c.img"), chapter(4, "Interview", 2998.172, image: "file:///d.img"),
            chapter(5, "Sachsen-Anhalt", 4077.979, image: "file:///e.img"), chapter(6, "Urteil", 4716.407, image: "file:///f.img"),
            chapter(7, "Korrektur", 5280.981, url: "https://example.org/korrektur"),
        ]
        let merged = ChapterMerge.merged(listed: listed, embedded: embedded)
        #expect(merged.map(\.name) == listed.map(\.name))
        #expect(merged.map(\.image) == [nil, "file:///b.img", "file:///c.img", "file:///d.img", "file:///e.img", "file:///f.img", nil, nil])
        #expect(merged[6].url == "https://example.org/korrektur")
    }

    // Millisekunden weichen zwischen Datei und Kapitelmarke ab; mehr als eine Sekunde gilt als anderes Kapitel.
    @Test func startsMatchWithinASecond() {
        let listed = [chapter(1, "A", 0), chapter(2, "B", 60)]
        let embedded = [chapter(1, "Erstes", 0.4, image: "file:///a.img"), chapter(2, "Zweites", 62, image: "file:///b.img")]
        #expect(ChapterMerge.merged(listed: listed, embedded: embedded).map(\.image) == ["file:///a.img", nil])
    }

    @Test func ownPicturesStay() {
        let listed = [chapter(1, "A", 0, image: "https://example.org/a.jpg")]
        let embedded = [chapter(1, "A", 0, image: "file:///a.img")]
        #expect(ChapterMerge.merged(listed: listed, embedded: embedded)[0].image == "https://example.org/a.jpg")
    }

    @Test func moreChaptersInTheAudioWinWhenTheListAddsNothing() {
        let listed = [chapter(1, "A", 0)]
        let embedded = [chapter(1, "A", 0), chapter(2, "B", 30)]
        #expect(ChapterMerge.merged(listed: listed, embedded: embedded).map(\.name) == ["A", "B"])
        #expect(ChapterMerge.merged(listed: [], embedded: embedded).map(\.name) == ["A", "B"])
        #expect(ChapterMerge.merged(listed: listed, embedded: []).map(\.name) == ["A"])
    }

    // Gemessen am 06.12.2026: Der Server lieferte eine Fassung mit eingefügter Werbung, 5863 statt 5613 s; die Kapitel in der Datei beginnen später als im Feed.
    @Test func theAudiosOwnTimesWinWhenAdsShiftTheChapters() {
        let listed = [
            chapter(1, "Begrüßung", 0), chapter(2, "Rente", 93.719), chapter(3, "Geheimdienste", 2118.915),
            chapter(4, "Interview", 2998.172), chapter(5, "Sachsen-Anhalt", 4077.979), chapter(6, "Urteil", 4716.407),
            chapter(7, "Korrektur", 5280.981), chapter(8, "Verabschiedung", 5589.696),
        ]
        let embedded = [
            chapter(1, "Begrüßung", 0), chapter(2, "Rente", 173.502, image: "file:///b.img"),
            chapter(3, "Geheimdienste", 2294.118, image: "file:///c.img"), chapter(4, "Interview", 3173.375, image: "file:///d.img"),
            chapter(5, "Sachsen-Anhalt", 4326.82, image: "file:///e.img"), chapter(6, "Urteil", 4965.248, image: "file:///f.img"),
            chapter(7, "Korrektur", 5529.822),
        ]
        let merged = ChapterMerge.merged(listed: listed, embedded: embedded)
        #expect(merged.map(\.name) == listed.map(\.name))
        #expect(merged.map(\.image) == [nil, "file:///b.img", "file:///c.img", "file:///d.img", "file:///e.img", "file:///f.img", nil, nil])
        #expect(merged.prefix(7).map(\.start) == embedded.map(\.start))
        // Das Kapitel, das nur der Feed kennt, rückt um den Versatz des Kapitels davor nach hinten.
        #expect(abs(merged[7].start - (5589.696 + 5529.822 - 5280.981)) < 0.001)
        #expect(merged.map(\.position) == Array(1...8))
        #expect(merged[1].end == 2294.118)
    }

    // Kleine Abweichungen in der Schreibweise des Titels zählen nicht.
    @Test func titlesMatchLoosely() {
        let listed = [chapter(1, "Rente: Mit viel Aufwand ein Reförmchen.", 10), chapter(2, "Ende", 100)]
        let embedded = [chapter(1, "RENTE: MIT VIEL AUFWAND EIN REFOERMCHEN.", 90, image: "file:///b.img"), chapter(2, "Ende", 180)]
        let merged = ChapterMerge.merged(listed: listed, embedded: embedded)
        #expect(merged.map(\.start) == [90, 180])
        #expect(merged[0].image == "file:///b.img")
        #expect(merged[0].name == "Rente: Mit viel Aufwand ein Reförmchen.")
    }
}
