import Foundation

/// The commands that turn the current group into the wanted one.
public struct GroupPlan: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case setMembers(target: String, add: [String], remove: [String])
        case transfer(fromQueue: String, toQueue: String)
    }

    /// Who leads the group afterwards; the app follows it.
    public let leader: String
    public let steps: [Step]

    /// Plans the change from `leader` with its `followers` to exactly the `wanted` players.
    /// The server cannot take the leader out of its own group, so when it leaves, the music moves to a
    /// remaining member first, which then leads. `wanted` comes in display order; nil means nobody would play.
    public static func change(
        leader: String, followers: [String], to wanted: [String], queueOf: (String) -> String = { $0 }
    ) -> GroupPlan? {
        var seen = Set<String>()
        let wanted = wanted.filter { seen.insert($0).inserted }
        guard !wanted.isEmpty else { return nil }
        if wanted.contains(leader) {
            let add = wanted.filter { $0 != leader && !followers.contains($0) }
            let remove = followers.filter { !wanted.contains($0) }
            let steps: [Step] = add.isEmpty && remove.isEmpty ? [] : [.setMembers(target: leader, add: add, remove: remove)]
            return GroupPlan(leader: leader, steps: steps)
        }
        let next = wanted.first { followers.contains($0) } ?? wanted[0]
        var steps: [Step] = []
        if !followers.isEmpty { steps.append(.setMembers(target: leader, add: [], remove: followers)) }
        steps.append(.transfer(fromQueue: queueOf(leader), toQueue: queueOf(next)))
        let rest = wanted.filter { $0 != next }
        if !rest.isEmpty { steps.append(.setMembers(target: next, add: rest, remove: [])) }
        return GroupPlan(leader: next, steps: steps)
    }
}

public extension MAClient {
    /// Runs a plan step by step; a failed step stops the rest, so no half-moved group starts playing elsewhere.
    func apply(_ plan: GroupPlan) async throws {
        for step in plan.steps {
            switch step {
            case .setMembers(let target, let add, let remove):
                try await setGroupMembers(of: target, adding: add, removing: remove)
            case .transfer(let source, let target):
                try await transfer(from: source, to: target)
            }
        }
    }
}
