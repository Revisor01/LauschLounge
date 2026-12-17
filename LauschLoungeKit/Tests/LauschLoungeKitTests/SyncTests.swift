import Foundation
import Testing
@testable import LauschLoungeKit


private actor Steps {
    var seen: [SyncProgress] = []
    func add(_ step: SyncProgress) { seen.append(step) }
}

/// Counts how many jobs run at once; some fail on purpose.
private actor Worker {
    let failing: Set<String>
    private(set) var widest = 0
    private var running = 0

    init(failing: Set<String>) {
        self.failing = failing
    }

    func run(_ path: String) async throws -> String {
        running += 1
        widest = max(widest, running)
        defer { running -= 1 }
        try await Task.sleep(for: .milliseconds(20))
        if failing.contains(path) { throw CancellationError() }
        return path
    }
}

@Suite("Sync")
struct SyncTests {
    @Test func boundedMapKeepsOrderWidthAndFailures() async {
        let worker = Worker(failing: ["s/b"])
        let steps = Steps()
        let outcomes = await boundedMap(["s/a", "s/b", "s/c", "s/d", "s/e"], width: 2, progress: { await steps.add($0) }) { path in
            try await worker.run(path)
        }
        #expect(outcomes.map { (try? $0.get()) != nil } == [true, false, true, true, true])
        #expect(await worker.widest == 2)
        #expect(await steps.seen.map(\.done) == [1, 2, 3, 4, 5])
        #expect(await steps.seen.last == SyncProgress(done: 5, total: 5))
    }

    @Test func fractionStaysInRange() {
        #expect(SyncProgress(total: 0).fraction == 0)
        #expect(SyncProgress(done: 1, total: 4).fraction == 0.25)
        #expect(SyncProgress(done: 5, total: 4).fraction == 1)
    }
}
