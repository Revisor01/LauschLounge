import Foundation
import Testing
@testable import LampionKit

private final class SpotifyRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URLRequest] = []
    func add(_ request: URLRequest) { lock.withLock { stored.append(request) } }
    var requests: [URLRequest] { lock.withLock { stored } }
}

private func reply(_ request: URLRequest, _ status: Int, _ body: String = "", headers: [String: String] = [:]) -> (Data, URLResponse) {
    (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
}

private func bodyString(_ data: Data?) -> String? { data.map { String(decoding: $0, as: UTF8.self) } }

@Suite("Spotify")
struct SpotifyTests {
    // MARK: Anmeldung

    // Beispiel aus RFC 7636, Anhang B.
    @Test func pkceChallengeMatchesRFCExample() {
        #expect(Spotify.PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func verifierHasAllowedLengthAndCharacters() {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        #expect(Spotify.PKCE.makeVerifier().count == 64)
        #expect(Spotify.PKCE.makeVerifier(length: 10).count == 43)
        #expect(Spotify.PKCE.makeVerifier(length: 500).count == 128)
        #expect(Spotify.PKCE.makeVerifier().allSatisfy { allowed.contains($0) })
        #expect(Spotify.PKCE.makeVerifier() != Spotify.PKCE.makeVerifier())
    }

    @Test func authorizeURLCarriesAllParameters() {
        let url = Spotify.authorizeURL(clientId: "client-1", redirectURI: "lampion://spotify", codeChallenge: "E9Mel", state: "s-1")
        #expect(url.absoluteString == "https://accounts.spotify.com/authorize?client_id=client-1&response_type=code&redirect_uri=lampion://spotify&state=s-1"
            + "&scope=user-library-read%20playlist-read-private%20playlist-read-collaborative%20user-read-recently-played%20user-top-read"
            + "%20user-read-playback-state%20user-modify-playback-state%20user-read-currently-playing%20user-follow-read"
            + "&code_challenge_method=S256&code_challenge=E9Mel")
    }

    @Test func callbackGivesCodeOnlyForMatchingState() throws {
        #expect(try Spotify.authorizationCode(from: URL(string: "lampion://spotify?code=AQD1&state=s-1")!, expectedState: "s-1") == "AQD1")
        #expect(throws: SpotifyError.stateMismatch) {
            try Spotify.authorizationCode(from: URL(string: "lampion://spotify?code=AQD1&state=other")!, expectedState: "s-1")
        }
        #expect(throws: SpotifyError.authorizationDenied("access_denied")) {
            try Spotify.authorizationCode(from: URL(string: "lampion://spotify?error=access_denied&state=s-1")!, expectedState: "s-1")
        }
    }

    @Test func tokenExchangeIsAFormPost() {
        let request = Spotify.tokenRequest(code: "AQD1", redirectURI: "lampion://spotify", clientId: "client-1", codeVerifier: "v~1.x")
        #expect(request.url?.absoluteString == "https://accounts.spotify.com/api/token")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(bodyString(request.httpBody) == "grant_type=authorization_code&code=AQD1&redirect_uri=lampion%3A%2F%2Fspotify&client_id=client-1&code_verifier=v~1.x")
    }

    @Test func refreshNeedsClientIdButNoSecret() {
        let request = Spotify.refreshRequest(refreshToken: "r/1+2", clientId: "client-1")
        #expect(request.httpMethod == "POST")
        #expect(bodyString(request.httpBody) == "grant_type=refresh_token&refresh_token=r%2F1%2B2&client_id=client-1")
    }

    // Felder wie im Antwortbeispiel der Spotify-Doku "Refreshing tokens", Werte ersetzt.
    @Test func tokenExpiresAfterTheGivenSeconds() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let token = try Spotify.token(from: fixture("spotify_token"), now: now)
        #expect(token.accessToken == "example-access-token")
        #expect(token.refreshToken == "example-refresh-token")
        #expect(token.tokenType == "Bearer")
        #expect(token.scope == ["user-library-read", "playlist-read-private"])
        #expect(token.expiresAt == Date(timeIntervalSince1970: 1_003_600))
        #expect(token.isExpired(at: now.addingTimeInterval(3539)) == false)
        #expect(token.isExpired(at: now.addingTimeInterval(3540)) == true)
    }

    @Test func refreshWithoutNewRefreshTokenKeepsTheOld() throws {
        let token = try Spotify.token(from: fixture("spotify_token_refresh"), now: Date(timeIntervalSince1970: 0), previousRefreshToken: "old")
        #expect(token.accessToken == "example-access-token-2")
        #expect(token.refreshToken == "old")
    }

    // MARK: Anfragen Bibliothek

    @Test func libraryRequests() {
        #expect(Spotify.savedAlbums(limit: 20, offset: 40).url.absoluteString == "https://api.spotify.com/v1/me/albums?limit=20&offset=40")
        #expect(Spotify.savedTracks().url.absoluteString == "https://api.spotify.com/v1/me/tracks?limit=50&offset=0")
        #expect(Spotify.myPlaylists(limit: 500).url.absoluteString == "https://api.spotify.com/v1/me/playlists?limit=50&offset=0")
        #expect(Spotify.playlistItems(playlistId: "3cEY", limit: 100, offset: 100).url.absoluteString
            == "https://api.spotify.com/v1/playlists/3cEY/items?limit=50&offset=100&additional_types=track")
        #expect(Spotify.albumTracks(albumId: "2up3").url.absoluteString == "https://api.spotify.com/v1/albums/2up3/tracks?limit=50&offset=0")
        #expect(Spotify.artistAlbums(artistId: "0TnO", limit: 10).url.absoluteString
            == "https://api.spotify.com/v1/artists/0TnO/albums?include_groups=album,single&limit=10&offset=0")
        #expect(Spotify.artistTopTracks(artistId: "0TnO").url.absoluteString == "https://api.spotify.com/v1/artists/0TnO/top-tracks")
        #expect(Spotify.followedArtists().url.absoluteString == "https://api.spotify.com/v1/me/following?type=artist&limit=50")
        #expect(Spotify.followedArtists(limit: 20, after: "0TnO").url.absoluteString == "https://api.spotify.com/v1/me/following?type=artist&limit=20&after=0TnO")
        #expect(Spotify.recentlyPlayed(limit: 20, before: Date(timeIntervalSince1970: 1_764_835_200)).url.absoluteString
            == "https://api.spotify.com/v1/me/player/recently-played?limit=20&before=1764835200000")
        #expect(Spotify.savedTracks().method == "GET")
        #expect(Spotify.savedTracks().body == nil)
    }

    @Test func searchIsCappedAtTenAndEncodesPlus() {
        let request = Spotify.search("AC/DC + Friends", limit: 50)
        #expect(request.url.absoluteString == "https://api.spotify.com/v1/search?q=AC/DC%20%2B%20Friends&type=album,artist,playlist,track&limit=10&offset=0")
        #expect(Spotify.search("x", types: [.track], limit: 3, offset: 6).url.absoluteString
            == "https://api.spotify.com/v1/search?q=x&type=track&limit=3&offset=6")
    }

    @Test func nextPageUsesTheGivenAddress() {
        let url = URL(string: "https://api.spotify.com/v1/me/tracks?offset=20&limit=20")!
        #expect(Spotify.nextPage(url) == Spotify.Request(url: url))
    }

    @Test func requestGetsBearerToken() {
        let get = Spotify.savedTracks().urlRequest(accessToken: "tok")
        #expect(get.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        #expect(get.httpMethod == "GET")
        #expect(get.value(forHTTPHeaderField: "Content-Length") == nil)
        let pause = Spotify.pause().urlRequest(accessToken: "tok")
        #expect(pause.httpMethod == "PUT")
        #expect(pause.value(forHTTPHeaderField: "Content-Length") == "0")
        let play = Spotify.play(uris: ["spotify:track:1"]).urlRequest(accessToken: "tok")
        #expect(play.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    // MARK: Anfragen Wiedergabe

    @Test func playWithContextOffsetAndDevice() {
        let request = Spotify.play(deviceId: "dev1", contextURI: "spotify:album:2up3", offset: .position(4), positionMs: 1500)
        #expect(request.method == "PUT")
        #expect(request.url.absoluteString == "https://api.spotify.com/v1/me/player/play?device_id=dev1")
        #expect(bodyString(request.body) == #"{"context_uri":"spotify:album:2up3","offset":{"position":4},"position_ms":1500}"#)
    }

    @Test func playWithTrackListAndUriOffset() {
        let request = Spotify.play(uris: ["spotify:track:a", "spotify:track:b"], offset: .uri("spotify:track:b"))
        #expect(request.url.absoluteString == "https://api.spotify.com/v1/me/player/play")
        #expect(bodyString(request.body) == #"{"offset":{"uri":"spotify:track:b"},"uris":["spotify:track:a","spotify:track:b"]}"#)
    }

    @Test func resumeHasNoBody() {
        #expect(Spotify.play().body == nil)
        #expect(Spotify.play().url.absoluteString == "https://api.spotify.com/v1/me/player/play")
    }

    @Test func transportCommands() {
        #expect(Spotify.pause(deviceId: "d").url.absoluteString == "https://api.spotify.com/v1/me/player/pause?device_id=d")
        #expect(Spotify.next().method == "POST")
        #expect(Spotify.next().url.absoluteString == "https://api.spotify.com/v1/me/player/next")
        #expect(Spotify.previous(deviceId: "d").method == "POST")
        #expect(Spotify.previous(deviceId: "d").url.absoluteString == "https://api.spotify.com/v1/me/player/previous?device_id=d")
        #expect(Spotify.seek(positionMs: 25000).url.absoluteString == "https://api.spotify.com/v1/me/player/seek?position_ms=25000")
        #expect(Spotify.seek(positionMs: -5, deviceId: "d").url.absoluteString == "https://api.spotify.com/v1/me/player/seek?position_ms=0&device_id=d")
        #expect(Spotify.volume(percent: 140).url.absoluteString == "https://api.spotify.com/v1/me/player/volume?volume_percent=100")
        #expect(Spotify.volume(percent: 30).method == "PUT")
        #expect(Spotify.shuffle(true).url.absoluteString == "https://api.spotify.com/v1/me/player/shuffle?state=true")
        #expect(Spotify.repeatMode(.one).url.absoluteString == "https://api.spotify.com/v1/me/player/repeat?state=track")
        #expect(Spotify.repeatMode(.all).url.absoluteString == "https://api.spotify.com/v1/me/player/repeat?state=context")
        #expect(Spotify.devices().url.absoluteString == "https://api.spotify.com/v1/me/player/devices")
        #expect(Spotify.playbackState().url.absoluteString == "https://api.spotify.com/v1/me/player?additional_types=track")
    }

    @Test func transferPlayback() {
        let request = Spotify.transfer(to: "dev2", play: true)
        #expect(request.method == "PUT")
        #expect(request.url.absoluteString == "https://api.spotify.com/v1/me/player")
        #expect(bodyString(request.body) == #"{"device_ids":["dev2"],"play":true}"#)
        #expect(bodyString(Spotify.transfer(to: "dev2").body) == #"{"device_ids":["dev2"]}"#)
    }

    // MARK: Antworten
    // Fixtures folgen dem Aufbau der Antwortbeispiele in der Web-API-Referenz (Stand 04.12.2026);
    // die Doku füllt sie mit "string", deshalb sind konkrete Werte eingesetzt. Kein Live-Konto verfügbar.

    @Test func savedTracksMapToItems() throws {
        let page = try Spotify.savedTracks(from: fixture("spotify_saved_tracks"))
        #expect(page.total == 42)
        #expect(page.limit == 20)
        #expect(page.offset == 0)
        #expect(page.next?.absoluteString == "https://api.spotify.com/v1/me/tracks?offset=20&limit=20")
        #expect(page.items.count == 2)
        let track = page.items[0]
        #expect(track.itemId == "11dFghVXANMlKmJXsNCbNl")
        #expect(track.provider == "spotify")
        #expect(track.uri == "spotify:track:11dFghVXANMlKmJXsNCbNl")
        #expect(track.mediaType == .track)
        #expect(track.name == "Feel This Moment")
        #expect(track.duration == 229.506)
        #expect(track.trackNumber == 3)
        #expect(track.discNumber == 1)
        #expect(track.year == 1981)
        #expect(track.artists.map(\.name) == ["Pitbull", "Chris Brown"])
        #expect(track.artists[0].uri == "spotify:artist:0TnOYISbd1XYRBk9myaseg")
        #expect(track.artists[0].mediaType == .artist)
        #expect(track.album?.itemId == "2up3OPMp9Tb4dAKM2erWXQ")
        #expect(track.album?.name == "Global Warming")
        #expect(track.album?.uri == "spotify:album:2up3OPMp9Tb4dAKM2erWXQ")
        #expect(track.images == [MediaImage(type: "thumb", path: "https://i.scdn.co/image/ab67616d0000b2730300", provider: "spotify", remotelyAccessible: true)])
        #expect(track.providerMappings == [ProviderMapping(
            itemId: "11dFghVXANMlKmJXsNCbNl", providerDomain: "spotify", providerInstance: "spotify",
            url: "https://open.spotify.com/track/11dFghVXANMlKmJXsNCbNl"
        )])
        #expect(page.items[1].discNumber == 2)
        #expect(page.items[1].subtitle == "Pitbull, Chris Brown")
    }

    @Test func savedAlbumsMapToItems() throws {
        let page = try Spotify.savedAlbums(from: fixture("spotify_saved_albums"))
        #expect(page.next == nil)
        #expect(page.hasMore == false)
        let album = try #require(page.items.first)
        #expect(album.mediaType == .album)
        #expect(album.uri == "spotify:album:2up3OPMp9Tb4dAKM2erWXQ")
        #expect(album.year == 1981)
        #expect(album.details.releaseDate == "1981-12")
        #expect(album.details.genres == ["dance pop"])
        #expect(album.artists.map(\.name) == ["Pitbull"])
        #expect(album.thumb?.path == "https://i.scdn.co/image/ab67616d0000b2730300")
    }

    @Test func playlistsReadNewAndOldCountField() throws {
        let page = try Spotify.playlists(from: fixture("spotify_playlists"))
        #expect(page.items.map(\.name) == ["Abendlieder", "Alte Liste"])
        #expect(page.items[0].uri == "spotify:playlist:3cEYpjA9oz9GiPac4AsH4n")
        #expect(page.items[0].mediaType == .playlist)
        #expect(page.items[0].publisher == "Beispielnutzer")
        #expect(page.items[0].details.description == "Lieder für den Abend")
        #expect(page.items[1].images.isEmpty)
        #expect(page.items[1].details.description == nil)

        struct Wrapper: Decodable { let items: [Spotify.Playlist] }
        let raw = try JSONDecoder().decode(Wrapper.self, from: fixture("spotify_playlists"))
        #expect(raw.items.map(\.itemCount) == [12, 50])
    }

    @Test func playlistItemsSkipLocalEpisodesAndGaps() throws {
        let page = try Spotify.playlistItems(from: fixture("spotify_playlist_items"))
        #expect(page.total == 5)
        // "item" ist das neue Feld, "track" das alte; beide werden gelesen.
        #expect(page.items.map(\.itemId) == ["11dFghVXANMlKmJXsNCbNl", "4iV5W9uYEdYUVa79Axb7Rh"])
    }

    @Test func albumTracksTakeTheGivenAlbum() throws {
        let album = try #require(try Spotify.savedAlbums(from: fixture("spotify_saved_albums")).items.first)
        let page = try Spotify.albumTracks(from: fixture("spotify_album_tracks"), album: album)
        #expect(page.items.map(\.name) == ["Global Warming", "Don't Stop the Party"])
        #expect(page.items[1].trackNumber == 2)
        #expect(page.items[1].duration == 200)
        #expect(page.items[0].album?.itemId == "2up3OPMp9Tb4dAKM2erWXQ")
        #expect(page.items[0].album?.mediaType == .album)
        #expect(page.items[0].thumb?.path == "https://i.scdn.co/image/ab67616d0000b2730300")
        #expect(page.items[0].year == 1981)
        #expect(page.next?.absoluteString == "https://api.spotify.com/v1/albums/2up3OPMp9Tb4dAKM2erWXQ/tracks?offset=2&limit=2")

        let bare = try Spotify.albumTracks(from: fixture("spotify_album_tracks"))
        #expect(bare.items[0].album == nil)
        #expect(bare.items[0].images.isEmpty)
    }

    @Test func artistAlbums() throws {
        let page = try Spotify.artistAlbums(from: fixture("spotify_artist_albums"))
        #expect(page.items.map(\.itemId) == ["2up3OPMp9Tb4dAKM2erWXQ", "4aawyAB9vmqN3uQ7FjRGTy"])
        #expect(page.items[1].year == 2012)
        #expect(page.items[1].images.isEmpty)
    }

    @Test func topTracks() throws {
        let tracks = try Spotify.topTracks(from: fixture("spotify_top_tracks"))
        #expect(tracks.map(\.name) == ["Feel This Moment", "Back in Time"])
    }

    @Test func followedArtistsPageByCursor() throws {
        let page = try Spotify.followedArtists(from: fixture("spotify_followed"))
        #expect(page.total == 7)
        #expect(page.cursor == "0TnOYISbd1XYRBk9myaseg")
        #expect(page.offset == nil)
        let artist = try #require(page.items.first)
        #expect(artist.mediaType == .artist)
        #expect(artist.uri == "spotify:artist:0TnOYISbd1XYRBk9myaseg")
        #expect(artist.details.genres == ["dance pop", "miami hip hop"])
        #expect(artist.thumb?.path == "https://i.scdn.co/image/ab67616d0000b2730300")
    }

    @Test func recentlyPlayed() throws {
        let page = try Spotify.recentlyPlayed(from: fixture("spotify_recent"))
        #expect(page.items.map(\.name) == ["Back in Time", "Feel This Moment"])
        #expect(page.cursor == "1764835200000")
        #expect(page.total == nil)
        #expect(page.next?.absoluteString == "https://api.spotify.com/v1/me/player/recently-played?before=1764835200000&limit=2")
    }

    @Test func searchResultsPerType() throws {
        let results = try Spotify.searchResults(from: fixture("spotify_search"))
        #expect(results.tracks?.items.map(\.name) == ["Feel This Moment"])
        #expect(results.tracks?.total == 120)
        #expect(results.artists?.items.map(\.name) == ["Pitbull"])
        #expect(results.albums?.items.map(\.mediaType) == [.album])
        // Spotify liefert in Playlist-Treffern gelegentlich null; das fällt heraus.
        #expect(results.playlists?.items.map(\.name) == ["Abendlieder"])
        #expect(results.playlists?.total == 40)
    }

    @Test func devicesIncludingRestrictedOne() throws {
        let devices = try Spotify.devices(from: fixture("spotify_devices"))
        #expect(devices.count == 2)
        #expect(devices[0].deviceId == "0d1841b0976bae2a3a310dd74c0f3df354899bc8")
        #expect(devices[0].name == "Kitchen speaker")
        #expect(devices[0].type == "Speaker")
        #expect(devices[0].isActive == true)
        #expect(devices[0].volumePercent == 59)
        #expect(devices[0].supportsVolume == true)
        #expect(devices[1].deviceId == nil)
        #expect(devices[1].isRestricted == true)
        #expect(devices[1].volumePercent == nil)
        #expect(devices[1].id == "Car")
    }

    @Test func playbackStateWithTrack() throws {
        let state = try #require(try Spotify.playbackState(from: fixture("spotify_playback")))
        #expect(state.isPlaying == true)
        #expect(state.progressMs == 61234)
        #expect(state.shuffle == true)
        #expect(state.repeatMode == .all)
        #expect(state.context?.uri == "spotify:playlist:3cEYpjA9oz9GiPac4AsH4n")
        #expect(state.context?.type == "playlist")
        #expect(state.device?.name == "Kitchen speaker")
        #expect(state.currentlyPlayingType == "track")
        #expect(state.item?.uri == "spotify:track:11dFghVXANMlKmJXsNCbNl")
        #expect(state.timestamp == 1_764_838_800_000)
    }

    @Test func nothingPlayingIsNil() throws {
        #expect(try Spotify.playbackState(from: Data()) == nil)
        #expect(try Spotify.playbackState(from: Data(" \n".utf8)) == nil)
    }

    @Test func imageChoice() {
        let images = [Spotify.Image(url: "big", width: 640, height: 640), Spotify.Image(url: "mid", width: 300, height: 300), Spotify.Image(url: "small", width: 64, height: 64)]
        #expect(Spotify.bestImage(images)?.path == "mid")
        #expect(Spotify.bestImage([Spotify.Image(url: "a", width: 64, height: 64), Spotify.Image(url: "b", width: 160, height: 160)])?.path == "b")
        #expect(Spotify.bestImage([Spotify.Image(url: "u", width: nil, height: nil)])?.path == "u")
        #expect(Spotify.bestImage([]) == nil)
    }

    @Test func idFromURI() {
        #expect(Spotify.id(fromURI: "spotify:track:11dFghVXANMlKmJXsNCbNl") == "11dFghVXANMlKmJXsNCbNl")
        #expect(Spotify.id(fromURI: "radio://station/x") == nil)
    }

    // MARK: Fehler und Client

    @Test func errorMapping() {
        #expect(Spotify.error(status: 204, data: Data(), retryAfter: nil) == nil)
        #expect(Spotify.error(status: 401, data: Data(), retryAfter: nil) == .unauthorized)
        #expect(Spotify.error(status: 429, data: Data(), retryAfter: "7") == .rateLimited(retryAfter: 7))
        #expect(Spotify.error(status: 429, data: Data(), retryAfter: nil) == .rateLimited(retryAfter: nil))
        let body = Data(#"{"error":{"status":404,"message":"Player command failed: No active device found","reason":"NO_ACTIVE_DEVICE"}}"#.utf8)
        #expect(Spotify.error(status: 404, data: body, retryAfter: nil)
            == .http(status: 404, message: "Player command failed: No active device found", reason: "NO_ACTIVE_DEVICE"))
        #expect(Spotify.error(status: 500, data: Data("oops".utf8), retryAfter: nil) == .http(status: 500, message: nil, reason: nil))
    }

    @Test func clientSendsBearerAndParses() async throws {
        let log = SpotifyRequestLog()
        let data = try fixture("spotify_saved_tracks")
        let client = SpotifyClient(token: { "tok-1" }, transport: { request in
            log.add(request)
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        let page = try await client.savedTracks(limit: 20)
        #expect(page.items.count == 2)
        #expect(log.requests.count == 1)
        #expect(log.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer tok-1")
        #expect(log.requests[0].url?.absoluteString == "https://api.spotify.com/v1/me/tracks?limit=20&offset=0")
    }

    @Test func clientReportsExpiredToken() async {
        let client = SpotifyClient(token: { "old" }, transport: { reply($0, 401, #"{"error":{"status":401,"message":"The access token expired"}}"#) })
        await #expect(throws: SpotifyError.unauthorized) { try await client.devices() }
    }

    @Test func clientReportsRateLimitWithWait() async {
        let client = SpotifyClient(token: { "t" }, transport: {
            reply($0, 429, #"{"error":{"status":429,"message":"Too many requests","reason":"QUOTA_EXCEEDED"}}"#, headers: ["Retry-After": "12"])
        })
        await #expect(throws: SpotifyError.rateLimited(retryAfter: 12)) { try await client.search("x") }
    }

    @Test func clientTreats204AsNothingPlaying() async throws {
        let client = SpotifyClient(token: { "t" }, transport: { reply($0, 204) })
        #expect(try await client.playbackState() == nil)
        try await client.perform(Spotify.pause())
    }

    @Test func tokenFailureStopsBeforeTheRequest() async {
        struct NoToken: Error {}
        let log = SpotifyRequestLog()
        let client = SpotifyClient(token: { throw NoToken() }, transport: { request in
            log.add(request)
            return reply(request, 200, "{}")
        })
        await #expect(throws: NoToken.self) { try await client.devices() }
        #expect(log.requests.isEmpty)
    }
}
