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
    /// Below this the watch is probably not on the wrist.
    public var offWristThreshold = 0.004
    /// A bump, or being moved from the charger to a table, is not yet being worn: these many
    /// motionless minutes in a row follow, within `nearMinutes`.
    public var restMinutes = 5
    public var nearMinutes = 10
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
                    otherwise: next?.date ?? .distantFuture))
            } else if let before, !before.charging, check.level >= before.level + minimumRise,
                      let middle = longestRest(in: epochs, from: before.date, to: check.date) {
                result.append(stretch(
                    around: middle, in: epochs, notBefore: before.date, otherwise: check.date))
            }
        }
        return result
    }

    /// From the minute the watch was put down to the minute it was put on again.
    private func stretch(
        around date: Date, in epochs: [Epoch], notBefore: Date, otherwise end: Date
    ) -> DateInterval {
        let after = epochs.firstIndex { $0.start > date } ?? epochs.count
        let down = epochs[..<after].indices.last { index in
            epochs[index].activity >= stillThreshold
                && !rests(in: epochs[max(0, index - nearMinutes)..<index])
        }
        let up = epochs[after...].indices.first { index in
            epochs[index].activity >= stillThreshold
                && !rests(in: epochs[(index + 1)..<min(epochs.count, index + 1 + nearMinutes)])
        }
        let start = min(max(down.map { epochs[$0].start } ?? notBefore, notBefore), date)
        return DateInterval(start: start, end: max(up.map { epochs[$0].start } ?? end, date))
    }

    private func rests(in minutes: ArraySlice<Epoch>) -> Bool {
        var run = 0
        for minute in minutes {
            run = minute.activity < offWristThreshold ? run + 1 : 0
            if run >= restMinutes { return true }
        }
        return false
    }

    /// The middle of the longest motionless stretch.
    private func longestRest(in epochs: [Epoch], from: Date, to: Date) -> Date? {
        var run: [Epoch] = [], longest: [Epoch] = []
        for epoch in epochs where epoch.start >= from && epoch.start < to {
            run = epoch.activity < offWristThreshold ? run + [epoch] : []
            if run.count > longest.count { longest = run }
        }
        return longest.count >= restMinutes ? longest[longest.count / 2].start : nil
    }
}
