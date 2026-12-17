import Foundation
import Testing
@testable import LauschLoungeKit

struct ChapterNotesTests {
    private func chapter(_ position: Int, _ name: String) -> Chapter {
        Chapter(position: position, name: name, start: Double(position * 60), end: nil)
    }

    // Aufbau wie in den Shownotes einer Folge vom 03.12.2026: je Kapitel eine h5-Überschrift mit dem Kapiteltitel und darunter Links.
    private let notes = """
    <h4 class="wp-block-heading">Die wichtigsten Themen der Woche:</h4>
    <ul><li>Rente: Mit viel Aufwand ein Reförmchen. Vielleicht.</li></ul>
    <h4 class="wp-block-heading"><strong>Quellen zu dieser Folge:</strong></h4>
    <br>
    <h5>
        Tickets für die Lage Live
    </h5>
    <ul><li><a href="https://example.org/live">Tickets</a></li></ul>
    <br>
    <h5>
        Rente: Mit viel Aufwand ein Ref&#xF6;rmchen. Vielleicht.
    </h5>
    <ul>
        <li><a href="https://example.org/rente-1">Rentenreform: Union fordert Korrekturen</a></li>
        <li><a href="https://example.org/rente-2">Stellungnahme der Rentenversicherung</a></li>
    </ul>
    <h5>Geheimdienste: Kritisierte Reform ist jetzt Gesetz</h5>
    <ul><li><a href="https://example.org/geheimdienste">Gesetzentwurf</a></li></ul>
    <h5>Leer</h5>
    <ul></ul>
    """

    @Test func eachChapterGetsTheNotesUnderItsHeading() {
        let chapters = [
            chapter(1, "Begrüßung"), chapter(2, "Rente: Mit viel Aufwand ein Reförmchen. Vielleicht."),
            chapter(3, "Geheimdienste: Kritisierte Reform ist jetzt Gesetz"), chapter(4, "Leer"),
        ]
        let found = ChapterNotes.split(notes, chapters: chapters)
        #expect(found.count == 4)
        #expect(found[0] == nil)
        let rente = found[1]
        #expect(rente?.contains("https://example.org/rente-1") == true)
        #expect(rente?.contains("https://example.org/rente-2") == true)
        #expect(rente?.contains("geheimdienste") == false)
        #expect(found[2]?.contains("https://example.org/geheimdienste") == true)
        // Eine Überschrift ohne Inhalt darunter gibt keine Notizen.
        #expect(found[3] == nil)
    }

    // Groß- und Kleinschreibung und Umlaut-Schreibweisen weichen zwischen Kapitelmarke und Shownotes ab.
    @Test func headingsMatchLoosely() {
        let found = ChapterNotes.split("<h3>RENTE: MIT VIEL AUFWAND EIN REFOERMCHEN. VIELLEICHT.</h3><p>Text</p>",
                                       chapters: [chapter(1, "Rente: Mit viel Aufwand ein Reförmchen. Vielleicht.")])
        #expect(found == ["<p>Text</p>"])
    }

    @Test func notesWithoutHeadingsGiveNothing() {
        #expect(ChapterNotes.split("<p>Nur Text</p>", chapters: [chapter(1, "A")]) == [nil])
        #expect(ChapterNotes.split("", chapters: []) == [])
    }
}

struct FeedNotesTests {
    // Kurze Beschreibung und ausführliche Shownotes nebeneinander, wie im Feed einer Folge vom 03.12.2026.
    private let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/">
    <channel><title>Beispiel</title>
    <item>
      <title>Folge 1</title>
      <guid>f1</guid>
      <description>Kurz gesagt.</description>
      <enclosure url="https://example.org/f1.mp3" length="10" type="audio/mpeg"/>
      <content:encoded><![CDATA[<h5>Rente</h5><ul><li><a href="https://example.org/rente">Quelle</a></li></ul>]]></content:encoded>
    </item>
    <item>
      <title>Folge 2</title>
      <guid>f2</guid>
      <description>Nur Beschreibung.</description>
      <enclosure url="https://example.org/f2.mp3" length="10" type="audio/mpeg"/>
    </item>
    </channel></rss>
    """

    @Test func showNotesKeepTheirMarkupBesideThePlainSummary() throws {
        let feed = try PodcastFeed.parse(Data(xml.utf8))
        #expect(feed.episodes[0].summary == "Kurz gesagt.")
        #expect(feed.episodes[0].notes == #"<h5>Rente</h5><ul><li><a href="https://example.org/rente">Quelle</a></li></ul>"#)
        #expect(feed.episodes[1].notes == nil)

        var subscription = PodcastSubscription(feed: URL(string: "https://example.org/feed.xml")!, title: "Beispiel")
        subscription.apply(feed, validators: nil, at: Date(timeIntervalSince1970: 0))
        let item = subscription.mediaItem(for: subscription.episodes[0])
        #expect(item.details.notes == feed.episodes[0].notes)
        #expect(item.details.description == "Kurz gesagt.")
    }

    // Folgen aus einem Zwischenspeicher von vor dieser Änderung haben das Feld nicht.
    @Test func storedEpisodesWithoutNotesStillLoad() throws {
        let old = #"{"id":"f1","title":"Folge 1","summary":"","audio":"https://example.org/f1.mp3","chapters":[]}"#
        let episode = try JSONDecoder().decode(FeedEpisode.self, from: Data(old.utf8))
        #expect(episode.notes == nil)
        let details = try JSONDecoder().decode(ItemDetails.self, from: Data(#"{"description":"x"}"#.utf8))
        #expect(details.notes == nil)
    }
}

struct FeedFormatTests {
    // Gespeicherte Folgen aus einem älteren Stand haben keine Shownotes mit Auszeichnung; der Server würde den unveränderten Feed mit 304 abweisen.
    @Test func olderStoredFeedsAreReadAgainInFull() {
        var subscription = PodcastSubscription(feed: URL(string: "https://example.org/feed.xml")!, title: "Beispiel")
        subscription.validators = FeedFetcher.Validators(etag: "e1")
        subscription.refreshed = Date(timeIntervalSince1970: 100)
        let again = LocalFeed.readAgainIfOlder([subscription], storedFormat: 0)
        #expect(again?.first?.validators == nil)
        #expect(again?.first?.refreshed == nil)
        #expect(again?.first?.title == "Beispiel")
        #expect(LocalFeed.readAgainIfOlder([subscription], storedFormat: LocalFeed.format) == nil)
    }

    // Feeds aus dem Stand vor den Transkripten kennen deren Adresse nicht; ohne neues Einlesen bleibt der Knopf im Player weg.
    @Test func feedsStoredBeforeTranscriptsAreReadAgain() {
        var subscription = PodcastSubscription(feed: URL(string: "https://example.org/feed.xml")!, title: "Beispiel")
        subscription.validators = FeedFetcher.Validators(etag: "e1")
        let again = LocalFeed.readAgainIfOlder([subscription], storedFormat: 3)
        #expect(again?.count == 1)
        #expect(again?.first?.validators == nil)
    }
}

struct FeedNotesLimitTests {
    private func episode(_ number: Int, notes: String?) -> FeedEpisode {
        FeedEpisode(id: "f\(number)", title: "Folge \(number)", published: Date(timeIntervalSince1970: Double(number) * 86_400),
                    audio: URL(string: "https://example.org/f\(number).mp3")!, notes: notes)
    }

    // Gemessen am 06.12.2026 über 31 Feeds: alle Shownotes der neuesten 100 Folgen je Podcast sind 11,3 MB, der neuesten 30 nur 3,8 MB.
    @Test func onlyTheNewestEpisodesKeepTheirMarkup() {
        let episodes = (1...150).map { episode($0, notes: "<h5>Kapitel</h5><p>Text</p>") }
        var subscription = PodcastSubscription(feed: URL(string: "https://example.org/feed.xml")!)
        subscription.apply(PodcastFeed(title: "Beispiel", episodes: episodes), validators: nil)
        #expect(LocalFeed.notesKept == 30)
        #expect(subscription.episodes.count == 150)
        #expect(subscription.episodes.prefix(30).allSatisfy { $0.notes != nil })
        #expect(subscription.episodes.dropFirst(30).allSatisfy { $0.notes == nil })
        #expect(subscription.episodes[0].title == "Folge 150")
    }

    // Auch Shownotes ohne Überschriften bleiben, damit die Folgenseite sie mit allen Links zeigt.
    @Test func notesWithoutHeadingsAreKept() throws {
        let xml = """
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>B</title>
        <item><title>F</title><guid>f</guid><description>Kurz.</description><enclosure url="https://example.org/f.mp3" type="audio/mpeg"/>
        <content:encoded><![CDATA[<p>Nur ein Absatz mit <a href="https://example.org">Link</a>.</p>]]></content:encoded></item>
        </channel></rss>
        """
        #expect(try PodcastFeed.parse(Data(xml.utf8)).episodes[0].notes == #"<p>Nur ein Absatz mit <a href="https://example.org">Link</a>.</p>"#)
    }

    // Wiederholen die Shownotes nur die Beschreibung, wird nichts doppelt gespeichert.
    @Test func notesThatRepeatTheDescriptionAreNotKept() throws {
        let xml = """
        <rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><title>B</title>
        <item><title>F</title><guid>f</guid><description><![CDATA[<p>Gleich.</p>]]></description><enclosure url="https://example.org/f.mp3" type="audio/mpeg"/>
        <content:encoded><![CDATA[ <p>Gleich.</p> ]]></content:encoded></item>
        </channel></rss>
        """
        #expect(try PodcastFeed.parse(Data(xml.utf8)).episodes[0].notes == nil)
    }
}

struct PlayStatesLoadTests {
    // Ein Stand, der vor dem Einlesen gesetzt wurde, darf die gespeicherten Markierungen nicht ersetzen.
    @Test func earlyChangesAreLaidOverTheStoredStates() throws {
        var stored = LocalPlayStates()
        for index in 0..<4000 { stored["e\(index)"] = PlayState(resumePositionMs: 0, fullyPlayed: true) }
        let data = try JSONEncoder().encode(stored)
        var loaded = LocalPlayStates.read(data).states
        loaded.merge(["e1": PlayState(resumePositionMs: 5000, fullyPlayed: false), "neu": PlayState(resumePositionMs: 1000)])
        #expect(loaded.states.count == 4001)
        #expect(loaded["e0"]?.fullyPlayed == true)
        #expect(loaded["e1"]?.resumePositionMs == 5000)
        #expect(loaded["neu"]?.resumePositionMs == 1000)
    }

    @Test func unreadableFileIsReportedNotTakenAsEmpty() {
        let broken = LocalPlayStates.read(Data("{\"states\": [kaputt".utf8))
        #expect(broken.unreadable)
        #expect(broken.states.states.isEmpty)
        let missing = LocalPlayStates.read(nil)
        #expect(!missing.unreadable)
    }
}
