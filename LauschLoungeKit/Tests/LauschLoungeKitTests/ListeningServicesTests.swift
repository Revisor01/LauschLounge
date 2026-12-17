import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("ListeningServices")
struct ListeningServicesTests {
    private let track = MediaItem(
        itemId: "t1", provider: "subsonic", name: "Junge", uri: "subsonic://track/t1", mediaType: .track,
        artists: [ItemReference(itemId: "a1", provider: "subsonic", name: "Die Ärzte", uri: "subsonic://artist/a1", mediaType: .artist)],
        album: ItemReference(itemId: "b1", provider: "subsonic", name: "Jazz ist anders", uri: "subsonic://album/b1", mediaType: .album),
        duration: 191.6, trackNumber: 3
    )

    private func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    private func form(_ request: URLRequest) -> [String: String] {
        let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
        let items = URLComponents(string: "?" + body)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test func trackNeedsArtistAndTitle() {
        #expect(ScrobbleTrack(track)?.artist == "Die Ärzte")
        #expect(ScrobbleTrack(track)?.album == "Jazz ist anders")
        let lonely = MediaItem(itemId: "x", provider: "plex", name: "Ohne", uri: "plex://track/x", mediaType: .track)
        #expect(ScrobbleTrack(lonely) == nil)
        let episode = MediaItem(itemId: "e", provider: "feed", name: "Folge", uri: "feed://e", mediaType: .podcastEpisode,
                                artists: track.artists)
        #expect(ScrobbleTrack(episode) == nil)
    }

    @Test func listenBrainzListen() throws {
        let request = ListenBrainz.submitRequest(token: "lb-1", track: try #require(ScrobbleTrack(track)), listenedAt: Date(timeIntervalSince1970: 1_796_429_194))
        #expect(request.url?.absoluteString == "https://api.listenbrainz.org/1/submit-listens")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Token lb-1")
        let body = try json(request)
        #expect(body["listen_type"] as? String == "single")
        let listen = try #require((body["payload"] as? [[String: Any]])?.first)
        #expect(listen["listened_at"] as? Int == 1_796_429_194)
        let metadata = try #require(listen["track_metadata"] as? [String: Any])
        #expect(metadata["artist_name"] as? String == "Die Ärzte")
        #expect(metadata["track_name"] as? String == "Junge")
        #expect(metadata["release_name"] as? String == "Jazz ist anders")
        let info = try #require(metadata["additional_info"] as? [String: Any])
        #expect(info["duration_ms"] as? Int == 191_600)
        #expect(info["tracknumber"] as? Int == 3)
        #expect(info["submission_client"] as? String == "Lausch Lounge")
    }

    @Test func listenBrainzPlayingNowHasNoTime() throws {
        let request = ListenBrainz.submitRequest(token: "lb-1", track: try #require(ScrobbleTrack(track)), listenedAt: nil)
        let body = try json(request)
        #expect(body["listen_type"] as? String == "playing_now")
        let listen = try #require((body["payload"] as? [[String: Any]])?.first)
        #expect(listen["listened_at"] == nil)
    }

    @Test func listenBrainzToken() throws {
        #expect(try ListenBrainz.userName(from: Data(#"{"code":200,"message":"Token valid.","valid":true,"user_name":"anna"}"#.utf8)) == "anna")
        #expect(throws: MAError.invalidCredentials) {
            try ListenBrainz.userName(from: Data(#"{"code":200,"message":"Token invalid.","valid":false}"#.utf8))
        }
        #expect(ListenBrainz.validateRequest(token: "lb-1").value(forHTTPHeaderField: "Authorization") == "Token lb-1")
    }

    // Erwartete Signaturen mit md5 aus der Kommandozeile nachgerechnet.
    @Test func lastFMScrobbleIsSigned() throws {
        let plain = MediaItem(
            itemId: "t1", provider: "plex", name: "Junge", uri: "plex://track/t1", mediaType: .track, artists: track.artists
        )
        let request = LastFM.scrobbleRequest(track: try #require(ScrobbleTrack(plain)), at: Date(timeIntervalSince1970: 1_796_429_194), key: "k1", secret: "geheim", session: "s1")
        let fields = form(request)
        #expect(fields["api_sig"] == "7c1eb212cc688720ca1bb68095c29c42")
        #expect(fields["method"] == "track.scrobble")
        #expect(fields["format"] == "json")
        #expect(fields["artist"] == "Die Ärzte")
        #expect(request.url == LastFM.endpoint)
        #expect(request.httpMethod == "POST")
    }

    @Test func lastFMSignInKeepsPlus() {
        let request = LastFM.sessionRequest(user: "anna", password: "pw+1", key: "k1", secret: "geheim")
        let fields = form(request)
        #expect(fields["api_sig"] == "eba5012becd3b1d68de2c46172517300")
        #expect(fields["password"] == "pw+1")
        #expect(String(data: request.httpBody ?? Data(), encoding: .utf8)?.contains("pw%2B1") == true)
    }

    @Test func lastFMSessionAndErrors() throws {
        let session = try LastFM.session(from: Data(#"{"session":{"subscriber":0,"name":"anna","key":"sk-9"}}"#.utf8))
        #expect(session.key == "sk-9")
        #expect(session.name == "anna")
        #expect(throws: MAError.invalidCredentials) { try LastFM.check(Data(#"{"error":4,"message":"Authentication Failed"}"#.utf8)) }
        #expect(throws: MAError.server(code: 29, details: "Rate Limit Exceeded")) {
            try LastFM.check(Data(#"{"error":29,"message":"Rate Limit Exceeded"}"#.utf8))
        }
        try LastFM.check(Data(#"{"scrobbles":{"@attr":{"accepted":1,"ignored":0}}}"#.utf8))
    }
}
