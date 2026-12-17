import Foundation
import Testing
@testable import LauschLoungeKit

@Suite("Episodenstände zwischen Geräten")
struct EpisodeSyncTests {
    private let morning = Date(timeIntervalSince1970: 1_800_000_000)
    private var evening: Date { morning.addingTimeInterval(36_000) }
    private let uri = "feed://episode/a"

    // Der ganze Episodenstand ist in iCloud ein einziger Wert; schreibt ein anderes Gerät ihn, steht dort dessen älterer Stand.
    @Test func anOlderStateFromAnotherDeviceDoesNotReplaceWhatWasHeardHere() {
        var states = LocalPlayStates()
        states.set(PlayState(resumePositionMs: 1_800_000, fullyPlayed: false), for: uri, at: evening)
        let changed = states.take([uri: Stamped(PlayState(resumePositionMs: 60_000, fullyPlayed: false), updated: morning)])
        #expect(!changed)
        #expect(states[uri]?.resumePositionMs == 1_800_000)
    }

    @Test func aNewerStateFromAnotherDeviceIsTaken() {
        var states = LocalPlayStates()
        states.set(PlayState(resumePositionMs: 60_000, fullyPlayed: false), for: uri, at: morning)
        let changed = states.take([uri: Stamped(PlayState(resumePositionMs: 0, fullyPlayed: true), updated: evening)])
        #expect(changed)
        #expect(states[uri] == PlayState(resumePositionMs: 0, fullyPlayed: true))
        // Derselbe Stand noch einmal ändert nichts mehr, auch nicht die Zeit.
        let step1 = states.take([uri: Stamped(PlayState(resumePositionMs: 0, fullyPlayed: true), updated: evening)])
        #expect(!step1)
        #expect(states.stamped[uri]?.updated == evening)
    }

    // Stände von vor dem Zeitvergleich tragen keine Zeit; iCloud gewinnt gegen sie wie bisher.
    @Test func aStateWithoutATimeGivesWay() {
        var states = LocalPlayStates()
        states[uri] = PlayState(resumePositionMs: 60_000, fullyPlayed: false)
        #expect(states.stamped[uri]?.updated == .distantPast)
        let step2 = states.take([uri: Stamped(PlayState(resumePositionMs: 300_000, fullyPlayed: false), updated: morning)])
        #expect(step2)
        #expect(states[uri]?.resumePositionMs == 300_000)
        // Das eigene Echo ohne Zeit ist nicht neuer und wird nicht übernommen.
        var echo = LocalPlayStates()
        echo[uri] = PlayState(resumePositionMs: 60_000, fullyPlayed: false)
        let step3 = echo.take([uri: Stamped(PlayState(resumePositionMs: 5, fullyPlayed: false), updated: .distantPast)])
        #expect(!step3)
    }

    @Test func aRemovalMarkChangesNothing() {
        var states = LocalPlayStates()
        states.set(PlayState(resumePositionMs: 60_000, fullyPlayed: false), for: uri, at: morning)
        let step4 = states.take([uri: Stamped(nil, updated: evening)])
        #expect(!step4)
        #expect(states[uri]?.resumePositionMs == 60_000)
    }

    @Test func timesSurviveBeingStoredAndGoWithForgottenEpisodes() throws {
        var states = LocalPlayStates()
        states.set(PlayState(resumePositionMs: 60_000, fullyPlayed: false), for: uri, at: morning)
        states.set(PlayState(resumePositionMs: 0, fullyPlayed: true), for: "feed://episode/b", at: evening)
        let back = try JSONDecoder().decode(LocalPlayStates.self, from: JSONEncoder().encode(states))
        #expect(back == states)
        #expect(back.stamped[uri] == Stamped(PlayState(resumePositionMs: 60_000, fullyPlayed: false), updated: morning))
        states.keep(only: [uri])
        #expect(Set(states.stamped.keys) == [uri])
        #expect(try JSONDecoder().decode(LocalPlayStates.self, from: JSONEncoder().encode(states)) == states)
    }

    // Die Datei einer älteren Fassung kennt keine Zeiten und muss lesbar bleiben.
    @Test func aFileFromBeforeStillReads() {
        let old = Data(#"{"states":{"feed://episode/a":{"resumePositionMs":60000,"fullyPlayed":false}}}"#.utf8)
        let read = LocalPlayStates.read(old)
        #expect(!read.unreadable)
        #expect(read.states[uri]?.resumePositionMs == 60_000)
        #expect(read.states.stamped[uri]?.updated == .distantPast)
    }

    // Ein fremdes Gerät hat den Wert in iCloud ersetzt: der neuere Stand von hier muss wieder hinein, sonst ist er für alle verloren.
    @Test func whatWasHeardHereGoesBackIntoAForeignState() {
        var here = LocalPlayStates()
        here.set(PlayState(resumePositionMs: 1_800_000, fullyPlayed: false), for: uri, at: evening)
        var cloud = CloudState()
        cloud.episodes[uri] = Stamped(PlayState(resumePositionMs: 60_000, fullyPlayed: false), updated: morning)
        cloud.episodes["feed://episode/b"] = Stamped(PlayState(resumePositionMs: 0, fullyPlayed: true), updated: morning)
        let step5 = cloud.mergeEpisodes(here.stamped)
        #expect(step5)
        #expect(cloud.episodes[uri] == Stamped(PlayState(resumePositionMs: 1_800_000, fullyPlayed: false), updated: evening))
        #expect(cloud.episodes["feed://episode/b"]?.value?.fullyPlayed == true)
        // Danach sind beide Seiten gleich: nichts mehr zu schreiben, hier nur die fremde Folge zu übernehmen.
        let step6 = cloud.mergeEpisodes(here.stamped)
        #expect(!step6)
        let step7 = here.take(cloud.episodes)
        #expect(step7)
        #expect(here[uri]?.resumePositionMs == 1_800_000)
        #expect(here["feed://episode/b"]?.fullyPlayed == true)
        let step8 = cloud.mergeEpisodes(here.stamped)
        #expect(!step8)
    }

    // Abonnements, Sender und Lesezeichen bleiben bei diesem Abgleich unberührt.
    @Test func mergingEpisodesLeavesTheRestAlone() {
        var cloud = CloudState()
        cloud.feeds["https://example.org/feed"] = Stamped("Sendung", updated: morning)
        let before = cloud
        var here = LocalPlayStates()
        here[uri] = PlayState(resumePositionMs: 60_000, fullyPlayed: false)
        let step9 = cloud.mergeEpisodes(here.stamped)
        #expect(step9)
        #expect(cloud.feeds == before.feeds)
        #expect(cloud.stations == before.stations)
        #expect(cloud.bookmarks == before.bookmarks)
    }
}
