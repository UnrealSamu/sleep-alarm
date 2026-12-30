import Foundation

/// What the Watch tells about a night once the wearer is up.
public struct NightSummary: Codable, Equatable, Sendable {
    public struct Details: Codable, Equatable, Sendable {
        /// One for each time out of bed, not for each walk.
        public var ups: [Date]
        /// Only an estimate, like the turns it comes from.
        public var turns: Int
        public var longestStill: TimeInterval
    }

    public var onset: Date
    /// The alarm, or getting up when that came first.
    public var end: Date
    /// Nil when the movement of the night could not be read to the end.
    public var details: Details?

    /// Walks closer than this belong to the same time out of bed: there and back.
    static let sameUp: TimeInterval = 15 * 60

    public var minutes: Int { max(0, Int((end.timeIntervalSince(onset) / 60).rounded())) }

    public init(onset: Date, end: Date) {
        self.onset = onset
        self.end = end
    }

    /// `epochs` must be sorted by start, `walks` are the active stretches with steps.
    public init(onset: Date, end: Date, epochs: [Epoch], walks: [DateInterval]) {
        self.init(onset: onset, end: end)
        let finder = MoveFinder()
        let night = epochs.filter { $0.start >= onset && $0.start < end }
        let moves = finder.moves(in: night, walks: walks.filter { $0.start >= onset && $0.start < end })
        var ups: [Date] = []
        var latest = Date.distantPast
        for move in moves where move.kind == .up {
            if move.date.timeIntervalSince(latest) > Self.sameUp { ups.append(move.date) }
            latest = move.date
        }
        details = Details(
            ups: ups, turns: moves.filter { $0.kind == .turn }.count,
            longestStill: finder.stillStretches(in: night).map(\.duration).max() ?? 0)
    }
}

/// Tells getting up for good from a trip to the bathroom, before the alarm rings.
/// The thresholds are starting values, not yet compared with real mornings.
public struct RiseFinder: Sendable {
    public var minimumSleep: TimeInterval = 3 * 3600
    public var minimumUp: TimeInterval = 15 * 60
    /// Standing still for a moment does not end the time out of bed.
    public var pause: TimeInterval = 5 * 60
    /// Resting this long afterwards means the wearer went back to bed.
    public var backToBed: TimeInterval = 20 * 60
    public var offWristThreshold = 0.004

    private let finder = MoveFinder()

    public init() {}

    /// The first stretch of movement long enough to be a morning and not followed by rest.
    /// Costs no question to the pedometer: on most checks of the night there is none.
    public func activePeriod(in epochs: [Epoch], onset: Date) -> DateInterval? {
        var periods: [DateInterval] = []
        for stretch in finder.activeStretches(in: epochs) where stretch.start >= onset.addingTimeInterval(minimumSleep) {
            if let last = periods.last, stretch.start.timeIntervalSince(last.end) <= pause {
                periods[periods.count - 1] = DateInterval(start: last.start, end: stretch.end)
            } else {
                periods.append(stretch)
            }
        }
        // A watch left on a table is stiller than any wrist: that is not going back to bed.
        let lastRest = finder.stillStretches(in: epochs).last { rest in
            rest.duration >= backToBed && epochs.contains {
                $0.start >= rest.start && $0.start < rest.end && $0.activity >= offWristThreshold
            }
        }
        return periods.first { period in
            period.duration >= minimumUp && period.start >= lastRest?.end ?? .distantPast
        }
    }

    /// The first two hours of the period in pieces of 5 minutes, to be checked for steps.
    public func pieces(of period: DateInterval) -> [DateInterval] {
        stride(from: 0.0, to: min(period.duration, 2 * 3600), by: 300).map {
            DateInterval(
                start: period.start.addingTimeInterval($0), duration: min(300, period.duration - $0))
        }
    }

    /// When the wearer got up. There and back is two walks: a morning has more, and lasts.
    public func rise(walks: [DateInterval]) -> Date? {
        guard walks.count >= 3, let first = walks.first, let last = walks.last,
              last.end.timeIntervalSince(first.start) >= minimumUp else { return nil }
        return first.start
    }
}
