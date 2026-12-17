/// What fits into the short lists a car shows.
public enum CarList {
    /// The rows around the current one, since some cars cut a list after twelve.
    public static func window(count: Int, current: Int?, limit: Int) -> Range<Int> {
        guard count > limit, limit > 0 else { return 0..<max(0, count) }
        let start = min(max(0, (current ?? 0) - 1), count - limit)
        return start..<(start + limit)
    }

    /// Both lists in a row, each item once.
    public static func joined(_ first: [MediaItem], _ second: [MediaItem], limit: Int) -> [MediaItem] {
        var seen = Set<String>()
        return Array((first + second).filter { seen.insert($0.uri).inserted }.prefix(limit))
    }
}
