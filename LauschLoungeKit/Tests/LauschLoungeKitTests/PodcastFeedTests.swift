import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Podcast feeds")
struct PodcastFeedTests {
    // Feeds am 04.12.2026 abgerufen, auf zwei Folgen gekürzt, Kontaktadressen ersetzt.
    @Test func readsChannelAndEpisodesWithInlineChapters() throws {
        let feed = try PodcastFeed.parse(fixture("feed_logbuch", ext: "xml"))
        #expect(feed.title == "Logbuch:Netzpolitik")
        #expect(feed.author == "Metaebene Personal Media - Tim Pritlove")
        #expect(feed.summary == "Einblicke und Ausblicke in das netzpolitische Geschehen")
        #expect(feed.image?.absoluteString == "https://media.metaebene.me/media/lnp/lnp-logo-600x600.jpg")
        #expect(feed.link?.absoluteString == "https://logbuch-netzpolitik.de")
        #expect(feed.episodes.count == 2)

        let episode = feed.episodes[0]
        #expect(episode.id == "ec82e771-f750-4a2b-b00f-a5f410339580")
        #expect(episode.title == "LNP565 Das Zahngold der Neuzeit")
        #expect(episode.audio.absoluteString == "http://logbuch-netzpolitik.de/podlove/file/9125/s/feed/c/mp3/lnp565-das-zahngold-der-neuzeit.mp3")
        #expect(episode.mimeType == "audio/mpeg")
        #expect(episode.bytes == 116_841_181)
        #expect(episode.duration == 11_680.0)
        #expect(episode.number == 565)
        #expect(episode.published == Date(timeIntervalSince1970: 1_795_828_404))
        #expect(episode.image?.absoluteString == "https://media.metaebene.me/media/lnp/lnp565-das-zahngold-der-neuzeit.jpg")
        #expect(episode.chaptersURL?.absoluteString == "http://logbuch-netzpolitik.de/lnp565-das-zahngold-der-neuzeit?chapters_format=pijson")
        #expect(episode.summary == "Nach einer technisch bedingten Pause heute eine lange Sendung, die gerade so eben mit dem Nachrichtenstrom mitkommt. Und wir reden sogar über GTA 6.")

        #expect(episode.chapters.count == 16)
        #expect(episode.chapters[0] == Chapter(position: 1, name: "Intro", start: 0, end: 30.966))
        #expect(episode.chapters[2].name == "LNP Salon")
        #expect(episode.chapters[2].start == 8 * 60 + 31.003)
        #expect(episode.chapters[15] == Chapter(position: 16, name: "Epilog", start: 2 * 3600 + 57 * 60 + 53.656, end: 11680))
    }

    @Test func readsMinuteDurationsAndStripsShowNoteMarkup() throws {
        let feed = try PodcastFeed.parse(fixture("feed_nova", ext: "xml"))
        #expect(feed.title == "Eine Stunde History - Deutschlandfunk Nova")
        #expect(feed.episodes.count == 2)
        let episode = feed.episodes[0]
        #expect(episode.title == "1215 - Die Magna Carta")
        #expect(episode.duration == 2_831.0)
        #expect(episode.published == Date(timeIntervalSince1970: 1_795_788_000))
        #expect(episode.chapters.isEmpty)
        #expect(episode.summary.hasPrefix("Im Juni 1215 verweigern die Adeligen in England dem König, Johann Ohneland, ihre Unterstützung."))
        #expect(!episode.summary.contains("<"))
        #expect(episode.summary.contains("\"Eine Stunde History\""))
        #expect(episode.summary.contains("• 1162: Dschingis Khan und das Mongolische Reich"))
    }

    @Test func readsSecondDurationsAndChannelWithoutAuthorTag() throws {
        let feed = try PodcastFeed.parse(fixture("feed_ole", ext: "xml"))
        #expect(feed.title == "Ole schaut hin")
        #expect(feed.author == "noz/shz")
        #expect(feed.summary.hasPrefix("Woher kommen eigentlich Sternschnuppen?"))
        #expect(feed.summary.contains("Geh' mit der blauen Eule"))
        let episode = feed.episodes[0]
        #expect(episode.id == "7b01fe69-3a1a-4286-a3ca-29c81f267311")
        #expect(episode.duration == 2791)
        #expect(episode.bytes == 55_826_157)
        #expect(episode.mimeType == "audio/mp3")
    }

    @Test func episodesWithoutAudioAreSkippedAndGuidFallsBackToTheFile() throws {
        let xml = """
        <rss version="2.0"><channel><title>T</title>
        <item><title>Nur Text</title><guid>a</guid></item>
        <item><title>Mit Ton</title><enclosure url="https://example.org/b.mp3" type="audio/mpeg" length="0"/></item>
        <item><title>Video und Ton</title><guid>c</guid>
          <enclosure url="https://example.org/c.mp4" type="video/mp4"/>
          <enclosure url="https://example.org/c.m4a" type="audio/mp4"/></item>
        </channel></rss>
        """
        let feed = try PodcastFeed.parse(Data(xml.utf8))
        #expect(feed.episodes.map(\.title) == ["Mit Ton", "Video und Ton"])
        #expect(feed.episodes[0].id == "https://example.org/b.mp3")
        #expect(feed.episodes[0].bytes == nil)
        #expect(feed.episodes[1].audio.absoluteString == "https://example.org/c.m4a")
    }

    @Test func truncatedFeedKeepsTheEpisodesReadSoFar() throws {
        let xml = """
        <rss version="2.0"><channel><title>T</title>
        <item><title>Eins</title><enclosure url="https://example.org/1.mp3"/></item>
        <item><title>Zwei</title><enclosure url="https://exa
        """
        let feed = try PodcastFeed.parse(Data(xml.utf8))
        #expect(feed.title == "T")
        #expect(feed.episodes.map(\.title) == ["Eins"])
    }

    @Test func htmlPageIsNotAFeed() {
        #expect(throws: FeedError.notAFeed) {
            try PodcastFeed.parse(Data("<html><body><title>x</title></body></html>".utf8))
        }
    }

    @Test(arguments: [
        ("409", 409.0), ("409.5", 409.5), ("05:40", 340.0), ("1:02:03", 3723.0), ("00:00:30.966", 30.966),
    ])
    func durations(_ text: String, _ seconds: Double) {
        #expect(FeedValues.seconds(text) == seconds)
    }

    @Test(arguments: ["", "abc", "1:2:3:4", "-5"])
    func invalidDurations(_ text: String) {
        #expect(FeedValues.seconds(text) == nil)
    }

    @Test(arguments: [
        ("Sat, 28 Nov 2026 01:13:24 +0000", 1_795_828_404.0),
        ("Sat, 28 Nov 2026 01:13:24 GMT", 1_795_828_404.0),
        ("28 Nov 2026 01:13:24 +0000", 1_795_828_404.0),
        ("Fri, 27 Nov 2026 15:00:00 +0100", 1_795_788_000.0),
        ("Sat, 28 Nov 2026 01:13 +0000", 1_795_828_380.0),
    ])
    func dates(_ text: String, _ timestamp: Double) {
        #expect(FeedValues.date(text) == Date(timeIntervalSince1970: timestamp))
    }

    @Test func entities() {
        #expect("Fu&szlig;ball &amp; M&uuml;nchen &#8211; &#x263A; &bogus; & frei".decodingHTMLEntities == "Fußball & München – ☺ &bogus; & frei")
    }
}

@Suite("OPML")
struct OPMLTests {
    @Test func readsNestedOutlinesOnceEach() throws {
        let xml = """
        <?xml version="1.0"?>
        <opml version="1.0"><head><title>Abos</title></head><body>
          <outline text="Nachrichten">
            <outline type="rss" text="Lage" xmlUrl="https://example.org/lage.xml"/>
            <outline type="rss" title="Logbuch" text="LNP" xmlURL="https://example.org/lnp.xml"/>
          </outline>
          <outline type="rss" text="Lage doppelt" xmlUrl="https://example.org/lage.xml"/>
          <outline type="link" text="Webseite" url="https://example.org"/>
          <outline type="rss" text="Kaputt" xmlUrl="feed://nicht-unterstuetzt"/>
        </body></opml>
        """
        let entries = try OPML.entries(in: Data(xml.utf8))
        #expect(entries == [
            OPML.Entry(title: "Lage", feed: URL(string: "https://example.org/lage.xml")!),
            OPML.Entry(title: "Logbuch", feed: URL(string: "https://example.org/lnp.xml")!),
        ])
    }

    @Test func writtenDocumentReadsBack() throws {
        let entries = [
            OPML.Entry(title: "A & B \"Podcast\"", feed: URL(string: "https://example.org/a.xml?x=1&y=2")!),
            OPML.Entry(title: "Zwei", feed: URL(string: "https://example.org/zwei")!),
        ]
        let data = OPML.document(title: "LauschLounge", entries: entries)
        #expect(try OPML.entries(in: data) == entries)
    }

    @Test func rssIsNotOPML() {
        #expect(throws: FeedError.notAFeed) {
            try OPML.entries(in: Data("<rss><channel/></rss>".utf8))
        }
    }
}

@Suite("Feed refresh")
struct FeedFetcherTests {
    private let feedURL = URL(string: "https://example.org/feed.xml")!

    @Test func sendsValidatorsBack() {
        let request = FeedFetcher.request(for: feedURL, validators: .init(etag: "\"abc\"", lastModified: "Fri, 04 Dec 2026 09:48:28 GMT"))
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"abc\"")
        #expect(request.value(forHTTPHeaderField: "If-Modified-Since") == "Fri, 04 Dec 2026 09:48:28 GMT")
        #expect(request.timeoutInterval == 120)
    }

    @Test func firstFetchHasNoValidators() {
        let request = FeedFetcher.request(for: feedURL, validators: nil)
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(request.value(forHTTPHeaderField: "If-Modified-Since") == nil)
    }

    @Test func notModifiedIsUnchanged() throws {
        let response = HTTPURLResponse(url: feedURL, statusCode: 304, httpVersion: nil, headerFields: nil)!
        guard case .unchanged = try FeedFetcher.result(data: Data(), response: response) else {
            Issue.record("304 must mean unchanged")
            return
        }
    }

    @Test func freshFeedCarriesItsValidators() throws {
        let response = HTTPURLResponse(url: feedURL, statusCode: 200, httpVersion: nil, headerFields: ["ETag": "W/\"1\"", "Last-Modified": "Sat, 28 Nov 2026 01:17:08 GMT"])!
        guard case .updated(let feed, let validators) = try FeedFetcher.result(data: fixture("feed_ole", ext: "xml"), response: response) else {
            Issue.record("200 must carry the feed")
            return
        }
        #expect(feed.episodes.count == 2)
        #expect(validators == .init(etag: "W/\"1\"", lastModified: "Sat, 28 Nov 2026 01:17:08 GMT"))
    }

    @Test func serverErrorThrowsItsStatus() {
        let response = HTTPURLResponse(url: feedURL, statusCode: 404, httpVersion: nil, headerFields: nil)!
        #expect(throws: MAError.server(code: 404, details: "HTTP 404")) {
            try FeedFetcher.result(data: Data(), response: response)
        }
    }
}

@Suite("Podcast-Suche")
struct PodcastSearchTests {
    // Antwort der iTunes-Suche vom 04.12.2026, gekürzt; der zweite Eintrag ohne Feed ist ergänzt.
    @Test func readsShowsWithFeedOnly() throws {
        let results = try PodcastSearch.results(from: fixture("itunes_search"))
        #expect(results.count == 1)
        #expect(results[0].name == "Logbuch:Netzpolitik")
        #expect(results[0].author == "Metaebene Personal Media - Tim Pritlove")
        #expect(results[0].feed.absoluteString == "https://feeds.metaebene.me/lnp/mp3")
        #expect(results[0].episodeCount == 568)
        #expect(results[0].artwork?.absoluteString.hasSuffix("600x600bb.jpg") == true)
    }

    @Test func requestAsksForShowsInTheCountry() throws {
        let request = try #require(PodcastSearch.request(term: "Lage der Nation", country: "DE"))
        let url = try #require(request.url)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.first { $0.name == "term" }?.value == "Lage der Nation")
        #expect(items.first { $0.name == "country" }?.value == "DE")
        #expect(items.first { $0.name == "entity" }?.value == "podcast")
        #expect(request.url?.host() == "itunes.apple.com")
    }

    @Test func chaptersFromTheJSONFile() throws {
        let chapters = try PodcastChapters.parse(try fixture("podcast_chapters"))
        #expect(chapters.map(\.name) == ["Begrüßung", "Thema der Woche", "Werbung", "Ausblick"])
        #expect(chapters.map(\.start) == [0, 125.5, 300, 410])
        #expect(chapters.map(\.end) == [125.5, 300, 410, 600])
        #expect(chapters[0].image == "https://cdn.example/kapitel1.jpg")
        #expect(chapters[1].url == "https://example.org/thema")
        #expect(chapters[2].image == nil)
        #expect(chapters[3].url == nil)
        #expect(chapters.map(\.position) == [1, 2, 3, 4])
    }

    @Test func theChaptersFileTravelsWithTheEpisode() throws {
        var feed = try PodcastFeed.parse(try fixture("feed_logbuch", ext: "xml"))
        feed.episodes[0].chaptersURL = URL(string: "https://cdn.example/folge.json")
        var subscription = PodcastSubscription(feed: URL(string: "https://feed.example/rss")!, title: feed.title)
        subscription.apply(feed, validators: nil)
        let item = try #require(subscription.episodeItems.first { $0.itemId == feed.episodes[0].id })
        #expect(item.chaptersURL?.absoluteString == "https://cdn.example/folge.json")
        #expect(!item.details.links.contains { $0.type == "website" && $0.url == "https://cdn.example/folge.json" })
    }

    @Test func episodeAndSeasonNumbersTravelWithTheEpisode() throws {
        var feed = try PodcastFeed.parse(try fixture("feed_logbuch", ext: "xml"))
        feed.episodes[0].number = 565
        feed.episodes[0].season = 3
        feed.episodes[1].number = nil
        feed.episodes[1].season = nil
        var subscription = PodcastSubscription(feed: URL(string: "https://feed.example/rss")!, title: feed.title)
        subscription.apply(feed, validators: nil)
        let numbered = try #require(subscription.episodeItems.first { $0.itemId == feed.episodes[0].id })
        #expect(numbered.trackNumber == 565)
        #expect(numbered.discNumber == 3)
        let plain = try #require(subscription.episodeItems.first { $0.itemId == feed.episodes[1].id })
        #expect(plain.trackNumber == nil)
        #expect(plain.discNumber == nil)
    }
}
