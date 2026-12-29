import Foundation

public struct HeartSample: Sendable {
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// Finds the moment the heart rate settles to a lower level. Only used afterwards, to
/// judge whether the heart rate would have helped: the alarm never depends on it.
public enum HeartAnalysis {
    /// Minutes in one bin, bins needed on each side, smallest drop that counts.
    static let bin = 5.0, side = 4, drop = 4.0

    /// Best split of the 5 minute averages into a higher and then a lower level.
    public static func onset(in samples: [HeartSample]) -> Date? {
        let groups = Dictionary(grouping: samples) {
            Int(($0.date.timeIntervalSince1970 / (bin * 60)).rounded(.down))
        }
        let keys = groups.keys.sorted()
        guard keys.count >= side * 2 else { return nil }
        let values: [Double] = keys.map { key in
            let group = groups[key] ?? []
            return group.reduce(0.0) { $0 + $1.value } / Double(group.count)
        }
        let total = values.reduce(0, +)
        var left = 0.0
        var best = 0.0
        var found: Int?
        for index in 0..<(values.count - side) {
            if index >= side {
                let before = Double(index), after = Double(values.count - index)
                let difference = left / before - (total - left) / after
                let gain = before * after * difference * difference
                if difference >= drop && gain > best {
                    best = gain
                    found = index
                }
            }
            left += values[index]
        }
        return found.map { Date(timeIntervalSince1970: Double(keys[$0]) * bin * 60) }
    }
}

/// One night, with the onset according to each source.
public struct HeartNight: Codable, Equatable, Identifiable, Sendable {
    public enum Verdict: Sendable { case fewData, noReference, notNeeded, helps, noHelp }

    public let id: String
    public var movement: Date
    public var heart: Date?
    public var apple: Date?
    public var samples: Int
    public var longestGap: TimeInterval

    public init(
        id: String, movement: Date, heart: Date?, apple: Date?,
        samples: Int, longestGap: TimeInterval
    ) {
        self.id = id
        self.movement = movement
        self.heart = heart
        self.apple = apple
        self.samples = samples
        self.longestGap = longestGap
    }

    /// In minutes, positive when the source says later than Apple. Apple's time is an
    /// estimate too, so this only means something over several nights.
    public var movementError: Int? { error(of: movement) }
    public var heartError: Int? { heart.flatMap { error(of: $0) } }

    public var verdict: Verdict {
        guard let movementError else { return .noReference }
        if abs(movementError) <= 10 { return .notNeeded }
        if samples < 24 || longestGap > 40 * 60 { return .fewData }
        guard let heartError else { return .noHelp }
        return abs(heartError) + 10 <= abs(movementError) ? .helps : .noHelp
    }

    private func error(of date: Date) -> Int? {
        apple.map { Int((date.timeIntervalSince($0) / 60).rounded()) }
    }
}
