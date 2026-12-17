import Testing
@testable import LauschLoungeKit

struct ListedPicturesTests {
    private func chapter(_ position: Int, _ name: String, _ start: Double, image: String? = nil) -> Chapter {
        Chapter(position: position, name: name, start: start, end: nil, image: image, url: nil)
    }

    // Der Feed bringt Bilder mit, die Datei hat vor „Thema“ 30 s Werbung mehr.
    @Test func listedPicturesStayAndTimesFollowTheAudio() {
        let listed = [chapter(1, "Intro", 0, image: "a"), chapter(2, "Thema", 60, image: "b")]
        let embedded = [chapter(1, "Intro", 0), chapter(2, "Thema", 90)]
        let merged = ChapterMerge.merged(listed: listed, embedded: embedded)
        #expect(merged.map(\.start) == [0, 90])
        #expect(merged.map(\.image) == ["a", "b"])
    }

    @Test func aLongerListInTheAudioDoesNotDropListedPictures() {
        let listed = [chapter(1, "Intro", 0, image: "a"), chapter(2, "Thema", 60, image: "b")]
        let embedded = [chapter(1, "Intro", 0), chapter(2, "Werbung", 30), chapter(3, "Thema", 60)]
        #expect(ChapterMerge.merged(listed: listed, embedded: embedded).map(\.image) == ["a", "b"])
    }

    // Ohne Bilder im Feed gewinnt weiter die längere Liste.
    @Test func aLongerListInTheAudioWinsWithoutListedPictures() {
        let listed = [chapter(1, "Intro", 0)]
        let embedded = [chapter(1, "Intro", 0), chapter(2, "Thema", 60)]
        #expect(ChapterMerge.merged(listed: listed, embedded: embedded).map(\.name) == ["Intro", "Thema"])
    }

    @Test func theTitleAtAPositionSkipsBlankNames() {
        let chapters = [chapter(1, "Intro", 0), chapter(2, " ", 60), chapter(3, "Thema", 90)]
        #expect(chapters.title(at: 10) == "Intro")
        #expect(chapters.title(at: 70) == nil)
        #expect(chapters.title(at: 95) == "Thema")
        #expect([Chapter]().title(at: 5) == nil)
    }
}
