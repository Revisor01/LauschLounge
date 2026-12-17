import Foundation
import Testing
@testable import LauschLoungeKit

struct PlexHistoryTests {
    // Aufbau wie /status/sessions/history/all?metadataItemID=<Album> am 04.12.2026 gegen Plex gemessen; Titel ersetzt.
    let history = Data("""
    {"MediaContainer":{"size":4,"Metadata":[
      {"historyKey":"/status/sessions/history/4","ratingKey":"906","title":"Lied C","type":"track","viewedAt":1796320400,"accountID":1,"deviceID":449},
      {"historyKey":"/status/sessions/history/3","ratingKey":"904","title":"Lied B","type":"track","viewedAt":1796311978,"accountID":1,"deviceID":449},
      {"historyKey":"/status/sessions/history/2","ratingKey":903,"title":"Lied A","type":"track","viewedAt":1796311850,"accountID":1,"deviceID":449},
      {"historyKey":"/status/sessions/history/1","ratingKey":"903","title":"Lied A","type":"track","viewedAt":1796311000,"accountID":1,"deviceID":45},
      {"historyKey":"/status/sessions/history/0","ratingKey":"900","title":"ohne Zeit","type":"track","deviceID":45}
    ]}}
    """.utf8)

    @Test func playsKeepTimeDeviceAndTitle() throws {
        let plays = try Plex.plays(from: history)
        #expect(plays.map(\.ratingKey) == ["906", "904", "903", "903"])
        #expect(plays.map(\.deviceID) == [449, 449, 449, 45])
        #expect(plays.first?.viewedAt == Date(timeIntervalSince1970: 1_796_320_400))
        #expect(plays.last?.title == "Lied A")
    }

    @Test func listeningsGroupPlaysOnOneDevice() throws {
        let listenings = try Plex.plays(from: history).listenings()
        #expect(listenings.count == 3)
        #expect(listenings[0].titles == ["Lied C"])
        #expect(listenings[1].titles == ["Lied A", "Lied B"])
        #expect(listenings[1].deviceID == 449)
        #expect(listenings[1].started == Date(timeIntervalSince1970: 1_796_311_850))
        #expect(listenings[1].ended == Date(timeIntervalSince1970: 1_796_311_978))
        #expect(listenings[2].deviceID == 45)
    }

    @Test func devicesReadNamesAndIdentifiers() throws {
        let data = Data("""
        {"MediaContainer":{"size":2,"Device":[
          {"id":449,"name":"iPhone","platform":"Generic","clientIdentifier":"abc","createdAt":1796277648},
          {"id":1,"name":"Chromecast","clientIdentifier":""},
          {"name":"ohne id"}
        ]}}
        """.utf8)
        #expect(try Plex.devices(from: data) == [
            Plex.Device(id: 449, name: "iPhone", clientIdentifier: "abc"),
            Plex.Device(id: 1, name: "Chromecast", clientIdentifier: ""),
        ])
    }

    @Test func emptyHistory() throws {
        #expect(try Plex.plays(from: Data(#"{"MediaContainer":{"size":0}}"#.utf8)).isEmpty)
        #expect([Plex.Play]().listenings().isEmpty)
    }
}
