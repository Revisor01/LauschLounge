import Foundation

/// Every fifth opening asks, by turns, for a tip until one was given and for a rating; never in a child's profile.
public struct FeedbackAsks: Codable, Equatable, Sendable {
    public enum Ask: String, Codable, Equatable, Sendable { case review, support }
    public enum Answer: Equatable, Sendable { case later, supported }

    static let every = 5

    public private(set) var opens = 0
    private var supportDone = false
    private var lastAsk: Ask?
    /// The opening that asked last, so one opening asks only once.
    private var askedAt: Int?

    enum CodingKeys: String, CodingKey { case opens, supportDone, lastAsk, askedAt }

    public init() {}

    /// Earlier versions counted listening days; only whether a tip was given carries over.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        opens = try c.decodeIfPresent(Int.self, forKey: .opens) ?? 0
        supportDone = try c.decodeIfPresent(Bool.self, forKey: .supportDone) ?? false
        lastAsk = try c.decodeIfPresent(Ask.self, forKey: .lastAsk)
        askedAt = try c.decodeIfPresent(Int.self, forKey: .askedAt)
    }

    public mutating func opened() {
        opens += 1
    }

    public func due(child: Bool) -> Ask? {
        guard !child, opens > 0, opens % Self.every == 0, askedAt != opens else { return nil }
        if supportDone { return .review }
        return lastAsk == .support ? .review : .support
    }

    public mutating func asked(_ ask: Ask) {
        lastAsk = ask
        askedAt = opens
    }

    public mutating func answered(_ answer: Answer) {
        if answer == .supported { supportDone = true }
    }
}
