import Foundation

/// The files of one book played in a row: which file holds a moment of the whole, and how far into it.
public struct PartTimeline: Sendable, Equatable {
    /// Where each file begins within the whole, in seconds, in playing order.
    public let starts: [Double]

    public init(starts: [Double]) {
        self.starts = starts.isEmpty ? [0] : starts
    }

    public var count: Int { starts.count }

    /// The file that holds a moment and the offset into it; moments before the start land at the top of the first.
    public func locate(_ seconds: Double) -> (index: Int, offset: Double) {
        let index = starts.lastIndex { $0 <= seconds } ?? 0
        return (index, max(0, seconds - starts[index]))
    }

    /// The moment of the whole for a position within one file.
    public func absolute(part: Int, offset: Double) -> Double {
        starts[min(max(part, 0), starts.count - 1)] + offset
    }

    /// Ob eine Meldung des Hörstands fällig ist; gemessen am ganzen Buch, weil der Versatz in jeder Datei bei null beginnt.
    public func reportDue(part: Int, offset: Double, last: Double, every: Double) -> Bool {
        abs(absolute(part: part, offset: offset) - last) >= every
    }

    /// How far the audio is in hand: the end of the loaded stretch around the playing moment, as a moment of the whole.
    public func loaded(part: Int, offset: Double, ranges: [ClosedRange<Double>]) -> Double? {
        // Right after a seek the stretch begins a little past the playing moment.
        guard let hit = ranges.first(where: { $0.lowerBound - 1 <= offset && offset <= $0.upperBound }) else { return nil }
        return absolute(part: part, offset: hit.upperBound)
    }
}
