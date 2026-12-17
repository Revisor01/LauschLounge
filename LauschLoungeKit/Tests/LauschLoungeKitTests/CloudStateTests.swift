import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("CloudState")
struct CloudStateTests {
    private let early = Date(timeIntervalSince1970: 1_796_000_000)
    private let late = Date(timeIntervalSince1970: 1_796_000_600)
    private let feed = "https://192.0.2.30/feed.xml"

    private func station(_ id: String) -> MediaItem {
        MediaItem(itemId: id, provider: "radio", name: "Sender \(id)", uri: "radio://station/\(id)", mediaType: .radio)
    }

    @Test func laterChangeWins() {
        var phone = CloudState()
        phone.episodes["e1"] = Stamped(PlayState(resumePositionMs: 60_000), updated: early)
        var pad = CloudState()
        pad.episodes["e1"] = Stamped(PlayState(resumePositionMs: 300_000), updated: late)
        #expect(phone.merge(pad) == true)
        #expect(phone.episodes["e1"]?.value?.resumePositionMs == 300_000)
        // Andersherum bleibt der neuere Stand stehen, und es ändert sich nichts.
        var other = pad
        #expect(other.merge(CloudState()) == false)
        other.episodes["e1"] = Stamped(PlayState(resumePositionMs: 300_000), updated: late)
        var old = CloudState()
        old.episodes["e1"] = Stamped(PlayState(resumePositionMs: 60_000), updated: early)
        #expect(other.merge(old) == false)
        #expect(other.episodes["e1"]?.value?.resumePositionMs == 300_000)
    }

    @Test func tieKeepsLocal() {
        var here = CloudState()
        here.feeds[feed] = Stamped("Hier", updated: early)
        var there = CloudState()
        there.feeds[feed] = Stamped("Dort", updated: early)
        #expect(here.merge(there) == false)
        #expect(here.feeds[feed]?.value == "Hier")
    }

    @Test func removalTravelsAsMark() {
        var phone = CloudState()
        phone.feeds[feed] = Stamped("Podcast", updated: early)
        var pad = CloudState()
        pad.feeds[feed] = Stamped(nil, updated: late)
        phone.merge(pad)
        #expect(phone.feeds[feed]?.isRemoved == true)
        #expect(phone.followed.isEmpty)
        let changes = phone.feedChanges(subscribed: [URL(string: feed)!])
        #expect(changes.drop == [URL(string: feed)!])
        #expect(changes.follow.isEmpty)
    }

    @Test func newFeedIsFollowed() {
        var state = CloudState()
        state.feeds[feed] = Stamped("Podcast", updated: early)
        let changes = state.feedChanges(subscribed: [])
        #expect(changes.follow == [URL(string: feed)!: "Podcast"])
        #expect(changes.drop.isEmpty)
    }

    @Test func stationsInOrderAdded() {
        var state = CloudState()
        state.stations["radio://station/b"] = Stamped(station("b"), updated: late)
        state.stations["radio://station/a"] = Stamped(station("a"), updated: early)
        state.stations["radio://station/c"] = Stamped(nil, updated: late)
        #expect(state.favoriteStations.map(\.itemId) == ["a", "b"])
    }

    @Test func trimKeepsNewestAndDropsOldMarks() {
        var state = CloudState()
        for index in 0..<5 {
            state.episodes["e\(index)"] = Stamped(PlayState(fullyPlayed: true), updated: early.addingTimeInterval(Double(index)))
        }
        state.feeds["alt"] = Stamped(nil, updated: early)
        state.feeds["frisch"] = Stamped(nil, updated: late)
        state.trim(episodes: 2, marksOlderThan: 300, now: late)
        #expect(Set(state.episodes.keys) == ["e3", "e4"])
        #expect(Set(state.feeds.keys) == ["frisch"])
    }

    // Gemessen am 05.12.2026: 1500 Folgenstände mit langen Adressen ergeben 305 kB, das Limit je Schlüssel ist 1 MB.
    @Test func fullStateStaysSmall() throws {
        var state = CloudState()
        for index in 0..<1500 {
            let uri = "feed://https%3A%2F%2Fpodcast.example%2Fshows%2Flanger-name%2Ffeed.xml/episode-\(UUID().uuidString)-\(index)"
            state.episodes[uri] = Stamped(PlayState(resumePositionMs: 1_234_567, fullyPlayed: false), updated: early)
        }
        let bytes = try JSONEncoder().encode(state.episodes).count
        #expect(bytes < 400_000)
    }
}
