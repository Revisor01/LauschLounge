import Foundation
import Testing
@testable import LauschLoungeKit

func fixture(_ name: String, ext: String = "json") throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

@Suite("Modelle")
struct ModelTests {
    @Test func audiobookFromServerCarriesChaptersAndSources() throws {
        let item = try JSONDecoder().decode(MediaItem.self, from: fixture("audiobook_item"))
        #expect(item.mediaType == .audiobook)
        #expect(item.providerMappings.map(\.providerDomain) == ["audiobookshelf"])
        #expect(item.providerMappings.first?.providerInstance == "audiobookshelf--s3Bfwsay")
        #expect(item.narrators == ["Dayan Kodua"])
        #expect(item.authors == ["Uve Teschner"])
        #expect(item.publisher == "Lausch")
        #expect(item.details.genres == ["Krimi", "Thriller"])
        #expect(item.details.chapters.count == 2)
        #expect(item.details.chapters[1] == Chapter(position: 2, name: "Kapitel 02", start: 91.845, end: 182.463333))
        #expect(item.details.links.isEmpty)
        #expect(item.thumb?.proxyId == "c76ecfae286e7605808348830fa6896bfbd9f93dd6fd89ad59c7f1bd3342aec8")
    }

    // Antwort von Music Assistant 2.10.15 (/info), abgefragt am 03.12.2026, Adresse ersetzt.
    @Test func serverInfoFromRealServer() throws {
        let info = try JSONDecoder().decode(ServerInfo.self, from: fixture("server_info"))
        #expect(info.serverVersion == "2.10.15")
        #expect(info.schemaVersion == 65)
        #expect(info.minSupportedSchemaVersion == 28)
        #expect(info.onboardDone == false)
        #expect(info.isSupported)
        #expect(info.baseUrl == "http://music.example:8095")
    }

    @Test func schemaBelowAuthenticationIsUnsupported() throws {
        let json = #"{"server_id":"x","server_version":"2.6.0","schema_version":27}"#
        let info = try JSONDecoder().decode(ServerInfo.self, from: Data(json.utf8))
        #expect(info.isSupported == false)
    }

    // Aus den Modellen von music-assistant/models (main, 03.12.2026) abgeleitet; durch echte Antwort ersetzen.
    @Test func playersDecodeLeniently() throws {
        let value = try JSONDecoder().decode(JSONValue.self, from: fixture("players_all"))
        guard case .array(let elements) = value else { Issue.record("keine Liste"); return }
        let players = elements.compactMap { try? $0.decode(Player.self) }
        #expect(players.count == 4)

        let kitchen = players[0]
        #expect(kitchen.name == "Küche")
        #expect(kitchen.playbackState == .playing)
        #expect(kitchen.volumeLevel == 35)
        #expect(kitchen.currentMedia?.title == "Clair de Lune")
        #expect(kitchen.currentMedia?.duration == 311)
        #expect(kitchen.queueId == "ap1a2b3c")
        #expect(kitchen.isSelectable)

        #expect(players[1].playbackState == .unknown)
        #expect(players[1].groupMembers == ["ap1a2b3c", "ap9"])
        #expect(players[1].queueId == "group1")

        #expect(players[2].playbackState == .paused)
        #expect(players[2].isSelectable == false)
        #expect(players[3].isSelectable == false)
    }

    @Test func queueDecodesCurrentItem() throws {
        let queue = try JSONDecoder().decode(PlayerQueue.self, from: fixture("player_queue"))
        #expect(queue.itemCount == 12)
        #expect(queue.repeatMode == .all)
        #expect(queue.shuffleEnabled)
        #expect(queue.currentItem?.title == "Clair de Lune")
        #expect(queue.currentItem?.subtitle == "Claude Debussy")
        #expect(queue.currentItem?.artwork?.proxyId == "p77")
        #expect(queue.nextItem == nil)
    }

    @Test func queuePositionInterpolatesWhilePlaying() throws {
        let queue = try JSONDecoder().decode(PlayerQueue.self, from: fixture("player_queue"))
        let later = Date(timeIntervalSince1970: 1_764_770_010)
        #expect(queue.position(at: later) == 50)
        let muchLater = Date(timeIntervalSince1970: 1_764_771_000)
        #expect(queue.position(at: muchLater) == 311)
        let moved = queue.withElapsedTime(100, at: later)
        #expect(moved.position(at: later) == 100)
        #expect(moved.position(at: later.addingTimeInterval(5)) == 105)
    }

    @Test func mixedLibraryDropsBrokenItems() throws {
        let items = try JSONDecoder().decode([LossyItem].self, from: fixture("library_mixed")).compactMap(\.item)
        #expect(items.count == 3)

        let book = items[0]
        #expect(book.itemId == "5")
        #expect(book.mediaType == .audiobook)
        #expect(book.subtitle == "Antoine de Saint-Exupéry, Ulrich Matthes")
        #expect(book.progress == 0.25)
        #expect(book.thumb?.remotelyAccessible == true)

        #expect(items[1].mediaType == .radio)
        #expect(items[1].images.isEmpty)

        let episode = items[2]
        #expect(episode.mediaType == .podcastEpisode)
        #expect(episode.subtitle == "Kirchenfunk")
        #expect(episode.progress == nil)
        #expect(episode.uri == "podcastfeed--p://podcast_episode/e1")
    }

    @Test func searchResultsSkipUnknownAndBrokenEntries() throws {
        let results = try JSONDecoder().decode(SearchResults.self, from: fixture("search"))
        #expect(results.artists.count == 1)
        #expect(results.tracks.count == 1)
        #expect(results.tracks[0].subtitle == "Claude Debussy")
        #expect(results.isEmpty == false)
    }

    @Test func libraryResultsComeFirst() throws {
        let json = #"{"tracks":[{"item_id":"1","provider":"spotify--a","name":"S1","uri":"spotify://track/1","media_type":"track"},{"item_id":"2","provider":"library","name":"L1","uri":"library://track/2","media_type":"track"},{"item_id":"3","provider":"spotify--a","name":"S2","uri":"spotify://track/3","media_type":"track"},{"item_id":"4","provider":"library","name":"L2","uri":"library://track/4","media_type":"track"}]}"#
        let results = try JSONDecoder().decode(SearchResults.self, from: Data(json.utf8)).libraryFirst()
        #expect(results.tracks.map(\.name) == ["L1", "L2", "S1", "S2"])
    }

    // Eine Folge ohne eigenes Bild zeigt das der Sendung, mit eigenem Bild ihr eigenes.
    @Test func anEpisodeWithoutPictureShowsItsPodcasts() {
        let show = MediaImage(path: "https://example.org/show.png", provider: "feed")
        let own = MediaImage(path: "https://example.org/episode.png", provider: "feed")
        let podcast = ItemReference(itemId: "p", provider: "feed", name: "Sendung", mediaType: .podcast, image: show)
        func episode(_ images: [MediaImage]) -> MediaItem {
            MediaItem(itemId: "e", provider: "feed", name: "Folge", uri: "feed://episode/e", mediaType: .podcastEpisode, images: images, podcast: podcast)
        }
        #expect(episode([]).thumb == show)
        #expect(episode([own]).thumb == own)
    }
}
