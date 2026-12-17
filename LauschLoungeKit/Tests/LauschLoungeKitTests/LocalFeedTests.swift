import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Podcasts auf dem iPhone")
struct LocalFeedTests {
    private let feedURL = URL(string: "https://example.org/lnp.xml")!

    private func subscription() throws -> PodcastSubscription {
        var subscription = PodcastSubscription(feed: feedURL, title: "Aus OPML", added: Date(timeIntervalSince1970: 0))
        subscription.apply(try PodcastFeed.parse(fixture("feed_logbuch", ext: "xml")), validators: .init(etag: "e1"), at: Date(timeIntervalSince1970: 100))
        return subscription
    }

    @Test func feedReplacesTheImportedName() throws {
        let subscription = try subscription()
        #expect(subscription.title == "Logbuch:Netzpolitik")
        #expect(subscription.validators?.etag == "e1")
        #expect(subscription.refreshed == Date(timeIntervalSince1970: 100))
        #expect(subscription.episodes.map(\.title) == ["LNP565 Das Zahngold der Neuzeit", "LNP564 Im Himmel regiert der liebe Gott"])
    }

    @Test func emptyFeedTitleKeepsTheName() {
        var subscription = PodcastSubscription(feed: feedURL, title: "Aus OPML")
        subscription.apply(PodcastFeed(), validators: nil)
        #expect(subscription.title == "Aus OPML")
        #expect(subscription.mediaItem.name == "Aus OPML")
    }

    @Test func episodesAreNewestFirstUniqueAndCapped() {
        let audio = URL(string: "https://example.org/a.mp3")!
        let episodes = (0..<(LocalFeed.episodeLimit + 20)).map {
            FeedEpisode(id: "e\($0)", title: "\($0)", published: Date(timeIntervalSince1970: Double($0)), audio: audio)
        }
        var subscription = PodcastSubscription(feed: feedURL)
        subscription.apply(PodcastFeed(title: "T", episodes: episodes.shuffled()), validators: nil)
        #expect(subscription.episodes.count == LocalFeed.episodeLimit)
        #expect(subscription.episodes.first?.id == "e\(LocalFeed.episodeLimit + 19)")
        #expect(subscription.episodes.last?.id == "e20")
    }

    @Test func repeatedGuidCountsOnce() {
        let audio = URL(string: "https://example.org/a.mp3")!
        var subscription = PodcastSubscription(feed: feedURL)
        subscription.apply(PodcastFeed(title: "T", episodes: [
            FeedEpisode(id: "x", title: "neu", published: Date(timeIntervalSince1970: 2), audio: audio),
            FeedEpisode(id: "x", title: "alt", published: Date(timeIntervalSince1970: 1), audio: audio),
            FeedEpisode(id: "y", title: "y", published: Date(timeIntervalSince1970: 3), audio: audio),
        ]), validators: nil)
        #expect(subscription.episodes.map(\.title) == ["y", "neu"])
    }

    @Test func podcastItemCarriesCoverAuthorAndNotes() throws {
        let podcast = try subscription().mediaItem
        #expect(podcast.mediaType == .podcast)
        #expect(podcast.isFromFeed)
        #expect(podcast.uri == LocalFeed.podcastURI(feed: feedURL))
        #expect(podcast.uri.hasPrefix("feed://podcast/"))
        #expect(podcast.publisher == "Metaebene Personal Media - Tim Pritlove")
        #expect(podcast.thumb?.path == "https://media.metaebene.me/media/lnp/lnp-logo-600x600.jpg")
        #expect(podcast.thumb?.provider == LocalFeed.provider)
        #expect(podcast.details.description == "Einblicke und Ausblicke in das netzpolitische Geschehen")
    }

    @Test func episodeItemPlaysFromThePublisher() throws {
        let subscription = try subscription()
        let episode = subscription.mediaItem(for: subscription.episodes[0])
        #expect(episode.mediaType == .podcastEpisode)
        #expect(episode.uri == LocalFeed.episodeURI(feed: feedURL, episode: "ec82e771-f750-4a2b-b00f-a5f410339580"))
        #expect(episode.downloadURL?.absoluteString == "http://logbuch-netzpolitik.de/podlove/file/9125/s/feed/c/mp3/lnp565-das-zahngold-der-neuzeit.mp3")
        #expect(episode.podcast?.uri == subscription.uri)
        #expect(episode.podcast?.name == "Logbuch:Netzpolitik")
        #expect(episode.duration == 11_680.0)
        #expect(episode.details.chapters.count == 16)
        #expect(episode.released == Date(timeIntervalSince1970: 1_795_828_404))
        #expect(episode.details.links.first?.url == "https://logbuch-netzpolitik.de/lnp565-das-zahngold-der-neuzeit")
    }

    @Test func urisStayTheSameAndDifferPerFeed() {
        let other = URL(string: "https://example.org/other.xml")!
        #expect(LocalFeed.episodeURI(feed: feedURL, episode: "1") == LocalFeed.episodeURI(feed: feedURL, episode: "1"))
        #expect(LocalFeed.episodeURI(feed: feedURL, episode: "1") != LocalFeed.episodeURI(feed: other, episode: "1"))
        #expect(LocalFeed.podcastURI(feed: feedURL) != LocalFeed.podcastURI(feed: other))
    }
}

@Suite("Umzug aus Music Assistant")
struct FeedMigrationTests {
    // Die Folge aus podcast_episode.json trägt "<Feed> <GUID>" als ID, wie der RSS-Anbieter von Music Assistant.
    @Test func episodeNamesItsFeedAndGuid() throws {
        let episode = try JSONDecoder().decode(MediaItem.self, from: fixture("podcast_episode"))
        let key = try #require(episode.feedEpisodeKey)
        #expect(key.feed.absoluteString == "https://feeds.simplecast.com/yEFOt1A_")
        #expect(key.id == "3da9b69e-45a8-41c0-b1f2-d70ec99bf02f")
    }

    @Test func podcastNamesItsFeed() {
        let podcast = MediaItem(
            itemId: "12", provider: "library", name: "Lage", uri: "library://podcast/12", mediaType: .podcast,
            providerMappings: [
                ProviderMapping(itemId: "12", providerDomain: "library", providerInstance: "library"),
                ProviderMapping(itemId: "https://example.org/lage.xml", providerDomain: "overcast", providerInstance: "overcast--a"),
            ]
        )
        #expect(podcast.subscribedFeed?.absoluteString == "https://example.org/lage.xml")
    }

    @Test func spotifyShowHasNoFeed() {
        let podcast = MediaItem(
            itemId: "4rOoJ6Egrf8K2IrywzwOMk", provider: "spotify", name: "S", uri: "spotify://podcast/4r", mediaType: .podcast,
            providerMappings: [ProviderMapping(itemId: "4rOoJ6Egrf8K2IrywzwOMk", providerDomain: "spotify", providerInstance: "spotify--a")]
        )
        #expect(podcast.subscribedFeed == nil)
    }

    @Test func adoptsHeardEpisodesWithoutOverwriting() throws {
        let feed = "https://example.org/lage.xml"
        func episode(_ guid: String, ms: Int, played: Bool) -> MediaItem {
            MediaItem(
                itemId: "\(feed) \(guid)", provider: "overcast--a", name: guid, uri: "overcast--a://podcast_episode/\(guid)",
                mediaType: .podcastEpisode, resumePositionMs: ms, fullyPlayed: played,
                providerMappings: [ProviderMapping(itemId: "\(feed) \(guid)", providerDomain: "overcast", providerInstance: "overcast--a")]
            )
        }
        var states = LocalPlayStates()
        let feedURL = try #require(URL(string: feed))
        states[LocalFeed.episodeURI(feed: feedURL, episode: "c")] = PlayState(resumePositionMs: 5_000, fullyPlayed: false)
        let adopted = states.adopt(from: [
            episode("a", ms: 0, played: true),
            episode("b", ms: 61_000, played: false),
            episode("c", ms: 0, played: true),
            episode("d", ms: 0, played: false),
        ])
        #expect(adopted == 2)
        #expect(states[LocalFeed.episodeURI(feed: feedURL, episode: "a")] == PlayState(resumePositionMs: 0, fullyPlayed: true))
        #expect(states[LocalFeed.episodeURI(feed: feedURL, episode: "b")] == PlayState(resumePositionMs: 61_000, fullyPlayed: false))
        #expect(states[LocalFeed.episodeURI(feed: feedURL, episode: "c")] == PlayState(resumePositionMs: 5_000, fullyPlayed: false))
        #expect(states[LocalFeed.episodeURI(feed: feedURL, episode: "d")] == nil)
    }

    @Test func statesSurviveAndForgetGoneEpisodes() throws {
        var states = LocalPlayStates()
        states["feed://episode/a"] = PlayState(resumePositionMs: 1_000, fullyPlayed: false)
        states["feed://episode/b"] = PlayState(resumePositionMs: 0, fullyPlayed: true)
        let decoded = try JSONDecoder().decode(LocalPlayStates.self, from: JSONEncoder().encode(states))
        #expect(decoded == states)
        states.keep(only: ["feed://episode/b"])
        #expect(states["feed://episode/a"] == nil)
        #expect(states["feed://episode/b"]?.fullyPlayed == true)
    }
}
