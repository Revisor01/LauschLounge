import Foundation
import Testing
@testable import LampionKit

/// Answers like a server with one Audiobookshelf library of three series; folders listed in `failing` do not answer.
private final class ShelfServer: CommandSending, @unchecked Sendable {
    private let lock = NSLock()
    private let failing: Set<String>
    private var running = 0
    private(set) var widest = 0

    init(failing: Set<String> = []) { self.failing = failing }

    func send(_ command: String, _ args: [String: JSONValue]) async throws -> JSONValue {
        if command == "providers" {
            return [["type": "music", "domain": "audiobookshelf", "instance_id": "abs--x", "name": "ABS", "available": true, "supported_features": []]]
        }
        let path = args["path"]?.stringValue ?? ""
        lock.withLock { running += 1; widest = max(widest, running) }
        defer { lock.withLock { running -= 1 } }
        try await Task.sleep(for: .milliseconds(5))
        if failing.contains(path) { throw MAError.timedOut }
        switch path {
        case "abs--x://": return [Self.folder("Bücher", path: "abs--x://lib")]
        case "abs--x://lib/s": return [Self.folder("..", path: "abs--x://"), Self.folder("A", path: "s/a"), Self.folder("B", path: "s/b"), Self.folder("C", path: "s/c")]
        default: return [Self.book(path + "-1"), Self.book(path + "-2")]
        }
    }

    private static func folder(_ name: String, path: String) -> JSONValue {
        ["item_id": .string(path), "provider": "abs--x", "name": .string(name), "uri": .string(path), "media_type": "folder", "path": .string(path)]
    }

    private static func book(_ id: String) -> JSONValue {
        ["item_id": .string(id), "provider": "abs--x", "name": .string(id), "uri": .string("abs--x://audiobook/\(id)"), "media_type": "audiobook"]
    }
}

private actor Steps {
    var seen: [SyncProgress] = []
    func add(_ step: SyncProgress) { seen.append(step) }
}

@Suite("Sync")
struct SyncTests {
    @Test func boundedMapKeepsOrderWidthAndFailures() async {
        let server = ShelfServer(failing: ["s/b"])
        let steps = Steps()
        let outcomes = await boundedMap(["s/a", "s/b", "s/c", "s/d", "s/e"], width: 2, progress: { await steps.add($0) }) { path in
            try await server.send("music/browse", ["path": .string(path)])
        }
        #expect(outcomes.map { (try? $0.get()) != nil } == [true, false, true, true, true])
        #expect(server.widest == 2)
        #expect(await steps.seen.map(\.done) == [1, 2, 3, 4, 5])
        #expect(await steps.seen.last == SyncProgress(done: 5, total: 5))
    }

    @Test func seriesSurviveOneSlowFolder() async throws {
        let earlier = AudiobookSeries(id: "s/b", name: "B", books: [MediaItem(itemId: "old", provider: "abs--x", name: "Alt", uri: "abs--x://audiobook/old", mediaType: .audiobook)])
        let steps = Steps()
        let refresh = try await MAClient(sender: ShelfServer(failing: ["s/b"])).audiobookSeries(previous: [earlier], width: 2) { await steps.add($0) }
        #expect(refresh.series.map(\.id) == ["s/a", "s/b", "s/c"])
        #expect(refresh.series[1].books.map(\.itemId) == ["old"])
        #expect(refresh.series[0].books.count == 2)
        #expect(refresh.failed == 1)
        #expect(!refresh.isComplete)
        #expect(await steps.seen.first == SyncProgress(done: 0, total: 3))
        #expect(await steps.seen.last == SyncProgress(done: 3, total: 3))
    }

    @Test func seriesWithoutAnyAnswerFail() async {
        let server = ShelfServer(failing: ["s/a", "s/b", "s/c"])
        await #expect(throws: MAError.self) { try await MAClient(sender: server).audiobookSeries() }
        let kept = AudiobookSeries(id: "s/a", name: "A", books: [])
        let refresh = try? await MAClient(sender: server).audiobookSeries(previous: [kept])
        #expect(refresh?.failed == 3)
        #expect(refresh?.series.map(\.id) == ["s/a"])
    }

    @Test func fractionStaysInRange() {
        #expect(SyncProgress(total: 0).fraction == 0)
        #expect(SyncProgress(done: 1, total: 4).fraction == 0.25)
        #expect(SyncProgress(done: 5, total: 4).fraction == 1)
    }
}
