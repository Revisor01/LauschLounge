/// Where titles put into a running queue land.
public enum QueueAdding {
    /// Right after the current title or at the end. Titles already heard come back; the current one stays where it is.
    public static func adding<Entry: Identifiable>(_ entries: [Entry], to queue: [Entry], current: Int, next: Bool) -> (queue: [Entry], current: Int) {
        guard queue.indices.contains(current) else { return (queue + entries, current) }
        // „Hinten anstellen“ lässt stehen, was ohnehin noch kommt.
        let keeps = Set(next ? [queue[current].id] : queue[current...].map(\.id))
        var seen = keeps
        let moving = entries.filter { seen.insert($0.id).inserted }
        let ids = Set(moving.map(\.id))
        let before = queue[..<current].filter { !ids.contains($0.id) }
        let after = queue[(current + 1)...].filter { !ids.contains($0.id) }
        let head = before + [queue[current]]
        return (next ? head + moving + after : head + after + moving, before.count)
    }
}
