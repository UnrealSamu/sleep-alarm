import Foundation

/// The battery of the Watch at one moment.
public struct BatteryCheck: Codable, Equatable, Sendable {
    public let date: Date
    public let charging: Bool
    /// Percent.
    public let level: Int

    public init(date: Date, charging: Bool, level: Int) {
        self.date = date
        self.charging = charging
        self.level = level
    }
}

/// watchOS only tells the battery at the moment it is asked, and the app is awake only
/// now and then. The movement tells when the watch was put on the charger and taken off.
public struct ChargeFinder: Sendable {
    public var stillThreshold = 0.02
    /// See `OnsetDetector`.
    public var wristThreshold = 0.004
    public var tableThreshold = 0.0008
    /// A bump, or being moved from the charger to a table, is not yet being worn: these many
    /// motionless minutes in a row follow, within `nearMinutes`.
    public var restMinutes = 5
    public var nearMinutes = 10
    /// After the charger the watch may lie on a desk in use, which looks like a sleeping wrist.
    /// It was a desk if the first to wear it, within these minutes, is awake for longer than
    /// one normally gets up at night.
    public var deskMinutes = 240
    public var awakeMinutes = 36
    public var awakeAmongMinutes = 45
    /// A higher level means a charge that no check has seen.
    public var minimumRise = 2

    public init() {}

    /// The stretches spent on the charger. Both lists must be sorted by date.
    public func charges(in epochs: [Epoch], checks: [BatteryCheck]) -> [DateInterval] {
        var result: [DateInterval] = []
        for (index, check) in checks.enumerated() {
            let before = index > 0 ? checks[index - 1] : nil
            if check.charging {
                let next = checks[(index + 1)...].first { !$0.charging }
                result.append(stretch(
                    around: check.date, in: epochs, notBefore: before?.date ?? .distantPast,
                    off: next?.date ?? .distantFuture))
            } else if let before, !before.charging, check.level >= before.level + minimumRise,
                      let hole = longestHole(in: epochs, from: before.date, to: check.date) {
                result.append(hole)
            }
        }
        return result
    }

    /// From the minute the watch was put down to the minute it was put on again. `off` is the
    /// first check that sees it off the charger.
    private func stretch(
        around date: Date, in epochs: [Epoch], notBefore: Date, off: Date
    ) -> DateInterval {
        let after = epochs.firstIndex { $0.start > date } ?? epochs.count
        let down = epochs[..<after].indices.last { index in
            epochs[index].activity >= stillThreshold
                && !rests(below: tableThreshold, in: epochs[max(0, index - nearMinutes)..<index])
        }
        /// The first movement that is not followed by rest.
        func up(above level: Double, rest: Double) -> Int? {
            epochs[after...].indices.first { index in
                epochs[index].activity >= level
                    && !rests(below: rest, in: epochs[(index + 1)..<min(epochs.count, index + 1 + nearMinutes)])
            }
        }
        let start = min(max(down.map { epochs[$0].start } ?? notBefore, notBefore), date)
        if let moved = up(above: stillThreshold, rest: wristThreshold),
           epochs[moved].start.timeIntervalSince(date) <= Double(deskMinutes) * 60,
           epochs[moved...].prefix(awakeAmongMinutes).filter({ $0.activity >= stillThreshold }).count >= awakeMinutes {
            return DateInterval(start: start, end: epochs[moved].start)
        }
        // The wearer may have fallen asleep at once: what is quiet after the charger is sleep,
        // unless it is motionless.
        let worn = up(above: wristThreshold, rest: tableThreshold).map { epochs[$0].start }
        return DateInterval(start: start, end: max(min(worn ?? off, off), date))
    }

    private func rests(below level: Double, in minutes: ArraySlice<Epoch>) -> Bool {
        var run = 0
        for minute in minutes {
            run = minute.activity < level ? run + 1 : 0
            if run >= restMinutes { return true }
        }
        return false
    }

    /// On the charger the Watch records nothing: a charge that no check has seen is a hole
    /// between two recorded minutes.
    private func longestHole(in epochs: [Epoch], from: Date, to: Date) -> DateInterval? {
        zip(epochs, epochs.dropFirst())
            .filter { $0.start < to && $1.start > from }
            .filter { $1.start.timeIntervalSince($0.start) > Double(restMinutes) * 60 }
            .map { DateInterval(start: $0.start.addingTimeInterval(60), end: $1.start) }
            .max { $0.duration < $1.duration }
    }
}
