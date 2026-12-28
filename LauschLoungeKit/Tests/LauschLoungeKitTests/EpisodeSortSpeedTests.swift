import Foundation
import Testing
@testable import LauschLoungeKit

struct EpisodeSortSpeedTests {
    /// 30 podcasts with 100 episodes each, dates in the three forms feeds send.
    static let episodes: [String: [MediaItem]] = {
        let forms = ["2026-11-%02dT08:%02d:00Z", "2026-11-%02dT08:%02d:00.250Z", "2026-11-%02dT08:%02d:00"]
        var result: [String: [MediaItem]] = [:]
        for show in 0..<30 {
            result["p\(show)"] = (0..<100).map { index in
                let date = String(format: forms[index % 3], index % 28 + 1, (index * 7 + show) % 60)
                return MediaItem(itemId: "\(show)-\(index)", provider: "feed", name: "Folge \(index)", uri: "feed://\(show)/\(index)",
                                 mediaType: .podcastEpisode, details: ItemDetails(releaseDate: date))
            }
        }
        return result
    }()

    @Test func sortingThousandsOfEpisodesStaysFast() {
        let start = ContinuousClock.now
        let all = EpisodeFeed.all(Self.episodes)
        let latest = EpisodeFeed.latest(Self.episodes)
        let due = AutoDownload.due(Self.episodes["p0"]!, keep: 3, isFinished: { _ in false }, isPresent: { _ in false })
        let elapsed = ContinuousClock.now - start
        print("MEASURE sort 3000 episodes: \(elapsed)")
        #expect(all.count == 3000)
        #expect(latest.count == 30)
        #expect(due.count == 3)
        let dates = all.compactMap(EpisodeFeed.releaseDate)
        #expect(dates.count == 3000)
        #expect(dates == dates.sorted(by: >))
        // Lokal 0,11 s; die CI-Rechner schwanken für denselben Code zwischen 0,15 und 0,42 s.
        #expect(elapsed < .seconds(1))
    }
}
