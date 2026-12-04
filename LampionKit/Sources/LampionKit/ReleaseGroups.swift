import Foundation

/// Episodes split under headings by when they came out, such as today and this week.
public enum ReleaseGroup: Int, CaseIterable, Sendable {
    case today, yesterday, thisWeek, thisMonth, older, undated

    /// The episodes in their given order, under the heading each falls into; empty headings are left out.
    public static func split(_ episodes: [MediaItem], now: Date = .now, calendar: Calendar = .current) -> [(group: ReleaseGroup, episodes: [MediaItem])] {
        let today = calendar.startOfDay(for: now)
        let day = { (offset: Int) in calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let yesterday = day(-1), week = day(-6), month = day(-29)
        var buckets: [ReleaseGroup: [MediaItem]] = [:]
        for episode in episodes {
            let group: ReleaseGroup
            switch episode.released {
            case nil: group = .undated
            case let date? where date >= today: group = .today
            case let date? where date >= yesterday: group = .yesterday
            case let date? where date >= week: group = .thisWeek
            case let date? where date >= month: group = .thisMonth
            default: group = .older
            }
            buckets[group, default: []].append(episode)
        }
        return allCases.compactMap { group in buckets[group].map { (group, $0) } }
    }
}
