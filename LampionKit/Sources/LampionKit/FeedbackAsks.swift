import Foundation

/// When to ask for a rating and, later, for a tip: only after the app has proved itself, rarely, and never in a child's profile.
public struct FeedbackAsks: Codable, Equatable, Sendable {
    public enum Ask: Equatable, Sendable { case review, support }
    public enum Answer: Equatable, Sendable { case later, never, supported }

    static let firstWait = 3.0
    static let reviewMoments = 5
    static let reviewAgain = 120.0
    static let supportWait = 14.0
    static let supportMoments = 15
    static let supportAgain = 60.0
    static let apart = 7.0

    public private(set) var firstUse: Date?
    /// Days with listening and spoken items heard to the end.
    public private(set) var moments = 0
    private var lastDay: String?
    private var reviewVersion: String?
    private var reviewAt: Date?
    private var supportAt: Date?
    private var supportDone = false

    public init() {}

    public mutating func started(at date: Date) {
        if firstUse == nil { firstUse = date }
    }

    public mutating func listened(at date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        guard day != lastDay else { return }
        lastDay = day
        moments += 1
    }

    public mutating func finished() {
        moments += 1
    }

    public func due(at now: Date, version: String, child: Bool) -> Ask? {
        guard !child, let firstUse else { return nil }
        let used = Self.days(from: firstUse, to: now)
        if used >= Self.firstWait, moments >= Self.reviewMoments, reviewVersion != version,
           reviewAt.map({ Self.days(from: $0, to: now) >= Self.reviewAgain }) ?? true {
            return .review
        }
        if !supportDone, used >= Self.supportWait, moments >= Self.supportMoments,
           reviewAt.map({ Self.days(from: $0, to: now) >= Self.apart }) ?? true,
           supportAt.map({ Self.days(from: $0, to: now) >= Self.supportAgain }) ?? true {
            return .support
        }
        return nil
    }

    public mutating func asked(_ ask: Ask, at date: Date, version: String) {
        switch ask {
        case .review:
            reviewVersion = version
            reviewAt = date
        case .support:
            supportAt = date
        }
    }

    public mutating func answered(_ answer: Answer) {
        if answer != .later { supportDone = true }
    }

    private static func days(from start: Date, to end: Date) -> Double {
        end.timeIntervalSince(start) / 86_400
    }
}
