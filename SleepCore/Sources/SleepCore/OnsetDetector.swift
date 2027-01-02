import Foundation

/// One minute of wrist movement. `activity` is the standard deviation of the
/// acceleration magnitude in that minute, in g.
public struct Epoch: Codable, Equatable, Sendable {
    public let start: Date
    public let activity: Double
    /// Only for the picture of the night. Optional, so that data saved by older versions
    /// can still be read.
    public let posture: Posture?
    /// The highest tilt of the forearm in that minute, in degrees.
    public let peak: Int?

    public init(start: Date, activity: Double, posture: Posture? = nil, peak: Int? = nil) {
        self.start = start
        self.activity = activity
        self.posture = posture
        self.peak = peak
    }
}

extension Array where Element == Epoch {
    /// Oldest first, each minute once. Everything that reads the night relies on this, and
    /// minutes saved on the Watch have been found out of order.
    public func ordered() -> [Epoch] {
        var result: [Epoch] = []
        result.reserveCapacity(count)
        for epoch in sorted(by: { $0.start < $1.start }) where epoch.start != result.last?.start {
            result.append(epoch)
        }
        return result
    }
}

/// Where gravity points, seen from the watch. Hundredths of g, to take little space.
public struct Posture: Codable, Equatable, Sendable {
    public let x: Int
    public let y: Int
    public let z: Int

    /// `x` runs along the forearm, `z` comes out of the screen.
    public init(x: Double, y: Double, z: Double) {
        self.x = Int((x * 100).rounded())
        self.y = Int((y * 100).rounded())
        self.z = Int((z * 100).rounded())
    }

    private var length: Double { Double(x * x + y * y + z * z).squareRoot() }

    /// Degrees between the forearm and the bed. Up and down are not told apart: that
    /// depends on the wrist and on the side of the crown.
    public var tilt: Int { Self.tilt(x: Double(x), length: length) }

    public static func tilt(x: Double, length: Double) -> Int {
        guard length > 0 else { return 0 }
        return Int((asin(min(abs(x) / length, 1)) * 180 / .pi).rounded())
    }

    public var roll: Int {
        guard y != 0 || z != 0 else { return 0 }
        return Int((atan2(Double(y), Double(-z)) * 180 / .pi).rounded())
    }

    public func angle(to other: Posture) -> Double {
        let lengths = length * other.length
        guard lengths > 0 else { return 0 }
        let cosine = Double(x * other.x + y * other.y + z * other.z) / lengths
        return acos(min(max(cosine, -1), 1)) * 180 / .pi
    }
}

/// Estimates when the wearer fell asleep from wrist movement alone.
/// This is NOT Apple's sleep algorithm, and the thresholds are uncalibrated
/// starting values: tune them against the data in the Health app.
public struct OnsetDetector: Sendable {
    public var stillThreshold = 0.02
    /// A wrist moves at least this much once in the window, even in the stillest sleep.
    public var twitchThreshold = 0.002
    /// Someone is wearing it: see `wornMinutes`.
    public var wristThreshold = 0.004
    /// A watch lying on something measures 0.0006-0.0007 g in the logs, the stillest hour
    /// of sleep 0.0009 g: below this for more than half of the window, nobody wears it.
    public var tableThreshold = 0.0008
    public var windowMinutes = 20
    public var minStillFraction = 0.9
    /// A candidate is rejected if a long active run follows it,
    public var rejectAwakeRunMinutes = 15
    /// or if so many minutes among these are active: a calm one now and then is not sleep.
    public var rejectAwakeMinutes = 18
    public var rejectAmongMinutes = 24
    public var rejectLookAheadMinutes = 90
    /// A charge tells more than movement, so it counts for longer: an hour or two still before
    /// the television, then the charger, is not the night.
    public var chargeLookAheadMinutes = 240
    public var longChargeMinutes = 45
    /// A bump on a table gives one or two lively minutes, a wrist more.
    public var wornMinutes = 3

    public init() {}

    /// `epochs` must be sorted by start. Returns the first accepted onset.
    /// Nothing that touches a stretch on the charger can be sleep.
    public func onset(in epochs: [Epoch], charging: [DateInterval] = []) -> Date? {
        guard epochs.count >= windowMinutes else { return nil }
        for first in 0...(epochs.count - windowMinutes) {
            let window = epochs[first..<(first + windowMinutes)]
            guard epochs[first].activity < stillThreshold,
                  isContiguous(window),
                  window.contains(where: { $0.activity >= twitchThreshold }),
                  window.filter({ $0.activity >= tableThreshold }).count * 2 >= windowMinutes,
                  !window.contains(where: { epoch in
                      charging.contains { epoch.start >= $0.start && epoch.start < $0.end }
                  })
            else { continue }
            let still = window.filter { $0.activity < stillThreshold }.count
            guard Double(still) >= minStillFraction * Double(windowMinutes) else { continue }
            if wokeUp(after: first, in: epochs, charging: charging) { continue }
            return epochs[first].start
        }
        return nil
    }

    private func isContiguous(_ window: ArraySlice<Epoch>) -> Bool {
        guard let a = window.first, let b = window.last else { return false }
        return b.start.timeIntervalSince(a.start) <= Double(window.count - 1) * 60 + 30
    }

    private func wokeUp(after first: Int, in epochs: [Epoch], charging: [DateInterval]) -> Bool {
        let start = epochs[first].start
        // Nobody puts the watch on the charger asleep: after a long charge, or one longer than
        // the rest before it, the night has yet to begin. Until the watch is worn again the onset
        // stays, because the wearer may have gone on sleeping without it.
        if charging.contains(where: {
            let rest = $0.start.timeIntervalSince(start)
            return rest > 0 && rest <= Double(chargeLookAheadMinutes) * 60
                && $0.duration >= min(rest, Double(longChargeMinutes) * 60) && isWorn(after: $0.end, in: epochs)
        }) { return true }
        let limit = start.addingTimeInterval(Double(rejectLookAheadMinutes) * 60)
        let active = epochs[(first + windowMinutes)...].prefix { $0.start <= limit }.map { $0.activity >= stillThreshold }
        var run = 0, count = 0
        for (index, isActive) in active.enumerated() {
            run = isActive ? run + 1 : 0
            count += isActive ? 1 : 0
            if index >= rejectAmongMinutes, active[index - rejectAmongMinutes] { count -= 1 }
            if run >= rejectAwakeRunMinutes || count >= rejectAwakeMinutes { return true }
        }
        return false
    }

    private func isWorn(after date: Date, in epochs: [Epoch]) -> Bool {
        epochs.reversed().prefix { $0.start >= date }.lazy.filter { $0.activity >= wristThreshold }
            .prefix(wornMinutes).count >= wornMinutes
    }
}
