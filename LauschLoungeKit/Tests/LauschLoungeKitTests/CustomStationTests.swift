import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Eigene Sender")
struct CustomStationTests {
    private let stream = URL(string: "https://stream.example.org/live.mp3")!

    @Test func stationFromAddress() {
        let station = CustomStation.item(name: " Radio Beispiel ", stream: stream)
        #expect(station.name == "Radio Beispiel")
        #expect(station.mediaType == .radio)
        #expect(station.provider == "radio")
        #expect(station.uri.hasPrefix("radio://custom/"))
        #expect(station.providerMappings.first?.url == "https://stream.example.org/live.mp3")
        #expect(CustomStation.isCustom(station))
        // Kein Eintrag im Verzeichnis, also auch keine Kennung, deren Abruf gezählt würde.
        #expect(RadioBrowser.uuid(fromURI: station.uri) == nil)
    }

    @Test func sameAddressSameStation() {
        let first = CustomStation.item(name: "A", stream: stream)
        let again = CustomStation.item(name: "B", stream: stream)
        #expect(first.uri == again.uri)
        #expect(first.uri != CustomStation.item(name: "A", stream: URL(string: "https://stream.example.org/other.mp3")!).uri)
    }

    @Test func withoutNameTheHostShows() {
        #expect(CustomStation.item(name: "", stream: stream).name == "stream.example.org")
    }

    @Test func plsNamesTheStream() {
        let pls = "[playlist]\nNumberOfEntries=2\nFile1=http://192.0.2.5:8000/live\nTitle1=Live\nFile2=http://192.0.2.5:8000/backup\nVersion=2\n"
        #expect(CustomStation.firstStream(inPlaylist: pls) == URL(string: "http://192.0.2.5:8000/live"))
    }

    @Test func m3uSkipsComments() {
        let m3u = "#EXTM3U\r\n#EXTINF:-1,Live\r\nhttps://stream.example.org/live.aac\r\n"
        #expect(CustomStation.firstStream(inPlaylist: m3u) == URL(string: "https://stream.example.org/live.aac"))
        #expect(CustomStation.firstStream(inPlaylist: "#EXTM3U\n") == nil)
    }

    @Test func playlistOrStream() {
        #expect(CustomStation.isPlaylist(URL(string: "https://a.example/radio.pls")!, contentType: nil))
        #expect(CustomStation.isPlaylist(URL(string: "https://a.example/radio.M3U")!, contentType: nil))
        #expect(CustomStation.isPlaylist(URL(string: "https://a.example/listen")!, contentType: "audio/x-scpls"))
        #expect(CustomStation.isPlaylist(URL(string: "https://a.example/listen")!, contentType: "audio/x-mpegurl; charset=utf-8"))
        // HLS spielt der Player selbst.
        #expect(!CustomStation.isPlaylist(URL(string: "https://a.example/live.m3u8")!, contentType: "application/vnd.apple.mpegurl"))
        #expect(!CustomStation.isPlaylist(stream, contentType: "audio/mpeg"))
    }
}
