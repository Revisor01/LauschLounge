import Foundation
import Testing
@testable import LauschLoungeKit

// Antworten am 04.12.2026 gegen Plex 1.43 im Heimnetz mitgeschnitten, auf wenige Einträge gekürzt, Kennungen ersetzt.
@Suite("PlexMusic")
struct PlexMusicTests {
    private let client = PlexMusicClient(base: URL(string: "http://192.0.2.10:32400")!, token: "tok-1", clientId: "c")

    @Test func onlyMusicSections() throws {
        let sections = try Plex.musicSections(from: fixture("plex_sections"))
        #expect(sections.map(\.key) == ["10", "4"])
        #expect(sections.map(\.title) == ["Kindermusik", "Musik"])
        #expect(sections[1].uuid == "2b3c4d5e-6f70-8192-a3b4-c5d6e7f80911")
    }

    @Test func artistsPage() throws {
        let page = try Plex.page(from: fixture("plex_artists"))
        #expect(page.totalSize == 947)
        #expect(page.offset == 0)
        #expect(page.nextOffset == 3)
        #expect(page.hasMore == true)
        #expect(page.items.map(\.name) == ["2–4 Family", "3 Doors Down", "3Berlin & Sasha"])
        let artist = page.items[1]
        #expect(artist.mediaType == .artist)
        #expect(artist.itemId == "15546")
        #expect(artist.provider == "plex")
        #expect(artist.uri == "plex://artist/15546")
        #expect(artist.images == [MediaImage(type: "thumb", path: "/library/metadata/15546/thumb/1796347324", provider: "plex")])
        // Ohne Bild bleibt die Liste leer, statt den Eintrag zu verlieren.
        #expect(page.items[2].images.count == 0)
    }

    @Test func albumMapping() throws {
        let page = try Plex.page(from: fixture("plex_albums"))
        #expect(page.totalSize == 1847)
        #expect(page.items.count == 3)
        let album = page.items[1]
        #expect(album.mediaType == .album)
        #expect(album.itemId == "14268")
        #expect(album.uri == "plex://album/14268")
        #expect(album.name == "*Unrockbar (2003)")
        #expect(album.year == 2003)
        #expect(album.images.first?.path == "/library/metadata/14268/thumb/1656464362")
        #expect(album.artists == [ItemReference(
            itemId: "13894", provider: "plex", name: "Die Ärzte", uri: "plex://artist/13894", mediaType: .artist,
            image: MediaImage(type: "thumb", path: "/library/metadata/13894/thumb/1795919164", provider: "plex")
        )])
    }

    @Test func trackMapping() throws {
        let tracks = try Plex.page(from: fixture("plex_album_tracks")).items
        #expect(tracks.count == 2)
        let track = tracks[1]
        #expect(track.mediaType == .track)
        #expect(track.itemId == "115098")
        #expect(track.provider == "plex")
        #expect(track.uri == "plex://track/115098")
        #expect(track.name == "The Great Before / U Seminar")
        #expect(track.duration == 199.066)
        #expect(track.trackNumber == 7)
        #expect(track.discNumber == 1)
        #expect(track.year == 2020)
        // originalTitle ist der Interpret des Titels, die Kennung bleibt die des Albuminterpreten.
        #expect(track.artists.map(\.name) == ["Trent Reznor and Atticus Ross"])
        #expect(track.artists.map(\.itemId) == ["115094"])
        #expect(track.artists.first?.uri == "plex://artist/115094")
        #expect(track.album == ItemReference(
            itemId: "115095", provider: "plex", name: "Soul: Original Motion Picture Soundtrack", uri: "plex://album/115095", mediaType: .album,
            image: MediaImage(type: "thumb", path: "/library/metadata/115095/thumb/1761444230", provider: "plex")
        ))
        #expect(track.providerMappings == [ProviderMapping(
            itemId: "115098", providerDomain: "plex", providerInstance: "plex", url: "/library/parts/113406/1667377035/file.m4a"
        )])
        #expect(track.plexRatingKey == "115098")
    }

    @Test func trackWithoutOriginalTitleUsesAlbumArtist() throws {
        let tracks = try Plex.page(from: fixture("plex_playlist_items")).items
        #expect(tracks.map(\.name) == ["Mit Pfefferminz Bin Ich Dein Prinz", "Have You Ever Seen the Rain?"])
        #expect(tracks[1].artists.map(\.name) == ["Creedence Clearwater Revival"])
        #expect(tracks[1].trackNumber == 17)
        #expect(tracks[1].duration == 160.055)
        #expect(tracks[1].providerMappings.first?.url == "/library/parts/26267/1474667740/file.m4a")
    }

    @Test func playlistMapping() throws {
        let page = try Plex.page(from: fixture("plex_playlists"))
        #expect(page.totalSize == 15)
        let playlist = page.items[0]
        #expect(playlist.mediaType == .playlist)
        #expect(playlist.uri == "plex://playlist/30176")
        #expect(playlist.name == "❤️ Tracks")
        #expect(playlist.duration == 856)
        #expect(playlist.images.first?.path == "/playlists/30176/composite/1796371672")
    }

    @Test func collectionsKnowTheirTrackCount() throws {
        #expect(try Plex.page(from: fixture("plex_playlists")).items[0].details.tracks == 4)
        let json = """
        {"MediaContainer": {"Metadata": [
            {"ratingKey": "9", "type": "album", "title": "Album", "leafCount": "16"},
            {"ratingKey": "10", "type": "track", "title": "Titel", "leafCount": 3}
        ]}}
        """
        let items = try Plex.page(from: Data(json.utf8)).items
        #expect(items[0].details.tracks == 16)
        #expect(items[1].details.tracks == nil)
        let stored = try JSONDecoder().decode(ItemDetails.self, from: JSONEncoder().encode(items[0].details))
        #expect(stored.tracks == 16)
        #expect(try JSONDecoder().decode(ItemDetails.self, from: Data("{}".utf8)).tracks == nil)
    }

    @Test func searchGroupsByKindAndSkipsMovies() throws {
        let results = try Plex.searchResults(from: fixture("plex_search"))
        #expect(results.artists.map(\.uri) == ["plex://artist/25737"])
        #expect(results.albums.map(\.uri) == ["plex://album/24241"])
        #expect(results.tracks.map(\.uri) == ["plex://track/25775", "plex://track/4966"])
        #expect(results.playlists.map(\.uri) == ["plex://playlist/128999"])
        #expect(results.tracks[0].album?.name == "1")
        #expect(results.tracks[0].duration == 123.576)
        #expect(results.isEmpty == false)
    }

    @Test func brokenEntriesAreSkipped() throws {
        let json = """
        {"MediaContainer": {"offset": "20", "totalSize": "23", "Metadata": [
            {"type": "track", "title": "Ohne Schlüssel"},
            {"ratingKey": 7, "type": "track", "title": "Zahl als Schlüssel", "duration": "5000", "index": "3", "Media": "kaputt"},
            {"ratingKey": "8", "type": "clip", "title": "Fremde Art"},
            {"ratingKey": "9", "type": "album", "title": "Nur Titel"}
        ]}}
        """
        let page = try Plex.page(from: Data(json.utf8))
        #expect(page.offset == 20)
        #expect(page.totalSize == 23)
        #expect(page.items.map(\.uri) == ["plex://track/7", "plex://album/9"])
        #expect(page.items[0].duration == 5)
        #expect(page.items[0].trackNumber == 3)
        #expect(page.items[0].providerMappings.first?.url == nil)
        #expect(page.items[0].artists.count == 0)
        #expect(page.items[1].artists.count == 0)
        #expect(page.items[1].year == nil)
        // Übersprungene Einträge zählen für die nächste Seite mit, sonst käme Eintrag 22 doppelt.
        #expect(page.nextOffset == 24)
        #expect(page.hasMore == false)
    }

    @Test func missingTotalSizeCountsTheItems() throws {
        let page = try Plex.page(from: Data(#"{"MediaContainer": {"size": 0}}"#.utf8))
        #expect(page.items.count == 0)
        #expect(page.totalSize == 0)
        #expect(page.hasMore == false)
    }

    @Test func streamURLIsTheOriginalFileWithToken() throws {
        let track = try Plex.page(from: fixture("plex_album_tracks")).items[0]
        #expect(client.streamURL(for: track)?.absoluteString == "http://192.0.2.10:32400/library/parts/113404/1667377041/file.m4a?X-Plex-Token=tok-1")
    }

    @Test func noStreamURLWithoutPart() throws {
        let album = try Plex.page(from: fixture("plex_albums")).items[0]
        #expect(client.streamURL(for: album) == nil)
        let foreign = MediaItem(itemId: "1", provider: "library", name: "x", uri: "library://track/1", mediaType: .track)
        #expect(client.streamURL(for: foreign) == nil)
    }

    // Kleinere Downloads: der Server wandelt in MP3 um, nur mit Abfrageparametern, sonst lehnt er ab.
    @Test func smallerDownloadAsksTheTranscoderForMP3() throws {
        let track = try Plex.page(from: fixture("plex_album_tracks")).items[1]
        let url = try #require(client.transcodedDownloadURL(for: track, session: "s-1"))
        #expect(url.absoluteString == "http://192.0.2.10:32400/music/:/transcode/universal/start.mp3?path=%2Flibrary%2Fmetadata%2F115098&mediaIndex=0&partIndex=0&protocol=http&directPlay=0&directStream=0&session=s-1&X-Plex-Client-Identifier=c&X-Plex-Product=Lausch%20Lounge&X-Plex-Platform=iOS&X-Plex-Token=tok-1")
    }

    @Test func noTranscodedDownloadForOtherItems() throws {
        let album = try Plex.page(from: fixture("plex_albums")).items[0]
        #expect(client.transcodedDownloadURL(for: album, session: "s") == nil)
        let foreign = MediaItem(itemId: "1", provider: "library", name: "x", uri: "library://track/1", mediaType: .track)
        #expect(client.transcodedDownloadURL(for: foreign, session: "s") == nil)
    }

    // Sterne der Nutzerin (0 bis 10, zwei je Stern) und wie oft Last.fm-Hörer den Titel kennen.
    @Test func tracksCarryRatingAndPopularity() throws {
        let json = """
        {"MediaContainer": {"Metadata": [
            {"ratingKey": "1", "type": "track", "title": "Gorilla", "userRating": 8.0, "ratingCount": 2317},
            {"ratingKey": "2", "type": "track", "title": "Still", "userRating": "6", "ratingCount": "1988"},
            {"ratingKey": "3", "type": "track", "title": "Unbekannt"}
        ]}}
        """
        let items = try Plex.page(from: Data(json.utf8)).items
        #expect(items.map(\.details.rating) == [8, 6, nil])
        #expect(items.map(\.details.popularity) == [2317, 1988, nil])
        let stored = try JSONDecoder().decode(ItemDetails.self, from: JSONEncoder().encode(items[0].details))
        #expect(stored.rating == 8)
        #expect(stored.popularity == 2317)
    }

    @Test func ratingIsAPutWithTheLibraryIdentifier() throws {
        let track = try Plex.page(from: fixture("plex_album_tracks")).items[1]
        let request = try #require(client.rateRequest(for: track, rating: 8))
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/:/rate?identifier=com.plexapp.plugins.library&key=115098&rating=8")
        #expect(request.value(forHTTPHeaderField: "X-Plex-Token") == "tok-1")
    }

    @Test func clearingARatingSendsMinusOne() throws {
        let track = try Plex.page(from: fixture("plex_album_tracks")).items[1]
        let request = try #require(client.rateRequest(for: track, rating: nil))
        #expect(request.url?.absoluteString == "http://192.0.2.10:32400/:/rate?identifier=com.plexapp.plugins.library&key=115098&rating=-1")
        let foreign = MediaItem(itemId: "1", provider: "library", name: "x", uri: "library://track/1", mediaType: .track)
        #expect(client.rateRequest(for: foreign, rating: 4) == nil)
    }

    @Test func imageURLUsesTheTranscoder() {
        let url = client.imageURL(path: "/library/metadata/45/thumb/1700000000", size: 300)
        #expect(url?.absoluteString == "http://192.0.2.10:32400/photo/:/transcode?width=300&height=300&minSize=1&upscale=1&url=%2Flibrary%2Fmetadata%2F45%2Fthumb%2F1700000000&X-Plex-Token=tok-1")
    }

    @Test func tracksCarrySizeAddedAndPlays() throws {
        let track = try #require(try Plex.page(from: fixture("plex_album_tracks")).items.first)
        #expect(track.details.bytes == 5_098_438)
        #expect(track.details.added == Date(timeIntervalSince1970: 1_667_378_339))
        #expect(track.details.plays == nil)
        let played = Data(#"""
        {"MediaContainer":{"size":1,"totalSize":1,"Metadata":[{"ratingKey":"7","type":"album","title":"A",
          "addedAt":1615596166,"viewCount":"12","lastViewedAt":1796000000,"Genre":[{"tag":"Jazz"},{"tag":"Soul"}]}]}}
        """#.utf8)
        let album = try #require(try Plex.page(from: played).items.first)
        #expect(album.details.plays == 12)
        #expect(album.details.lastPlayed == Date(timeIntervalSince1970: 1_796_000_000))
        #expect(album.details.genres == ["Jazz", "Soul"])
    }

    @Test func detailsFromEarlierCachesStillDecode() throws {
        let old = Data(#"{"description":"x","genres":[],"chapters":[],"links":[]}"#.utf8)
        let details = try JSONDecoder().decode(ItemDetails.self, from: old)
        #expect(details.bytes == nil && details.added == nil && details.plays == nil)
        var full = details
        full.bytes = 9
        full.added = Date(timeIntervalSince1970: 100)
        #expect(try JSONDecoder().decode(ItemDetails.self, from: JSONEncoder().encode(full)) == full)
    }
}
