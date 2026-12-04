import Foundation

/// How far a load that runs in many steps has come.
public struct SyncProgress: Sendable, Equatable {
    public var done: Int
    public var total: Int

    public init(done: Int = 0, total: Int) {
        self.done = done
        self.total = total
    }

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }
}

/// Runs `work` for every element, at most `width` at a time, and returns the outcomes in input order.
/// The server answers a few requests quickly but stalls on dozens at once, so callers stay narrow.
public func boundedMap<Element: Sendable, Output: Sendable>(
    _ elements: [Element],
    width: Int,
    progress: (@Sendable (SyncProgress) async -> Void)? = nil,
    _ work: @escaping @Sendable (Element) async throws -> Output
) async -> [Result<Output, Error>] {
    var results = [Result<Output, Error>?](repeating: nil, count: elements.count)
    await withTaskGroup(of: (Int, Result<Output, Error>).self) { group in
        var next = 0
        func addNext() {
            guard next < elements.count else { return }
            let index = next
            let element = elements[index]
            next += 1
            group.addTask {
                do { return (index, .success(try await work(element))) } catch { return (index, .failure(error)) }
            }
        }
        for _ in 0..<max(1, width) { addNext() }
        var done = 0
        for await (index, result) in group {
            results[index] = result
            done += 1
            await progress?(SyncProgress(done: done, total: elements.count))
            addNext()
        }
    }
    return results.map { $0 ?? .failure(CancellationError()) }
}
