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
    /// Below this for the whole window, the watch is probably on a table.
    public var offWristThreshold = 0.004
    public var windowMinutes = 20
    public var minStillFraction = 0.9
    /// A candidate is rejected if a long active run follows it.
    public var rejectAwakeRunMinutes = 15
    public var rejectLookAheadMinutes = 90

    public init() {}

    /// `epochs` must be sorted by start. Returns the first accepted onset.
    /// Nothing that touches a stretch on the charger can be sleep.
    public func onset(in epochs: [Epoch], charging: [DateInterval] = []) -> Date? {
        guard epochs.count >= windowMinutes else { return nil }
        for first in 0...(epochs.count - windowMinutes) {
            let window = epochs[first..<(first + windowMinutes)]
            guard epochs[first].activity < stillThreshold,
                  isContiguous(window),
                  window.contains(where: { $0.activity >= offWristThreshold }),
                  !window.contains(where: { epoch in
                      charging.contains { epoch.start >= $0.start && epoch.start < $0.end }
                  })
            else { continue }
            let still = window.filter { $0.activity < stillThreshold }.count
            guard Double(still) >= minStillFraction * Double(windowMinutes) else { continue }
            if wokeUp(after: first, in: epochs) { continue }
            return epochs[first].start
        }
        return nil
    }

    private func isContiguous(_ window: ArraySlice<Epoch>) -> Bool {
        guard let a = window.first, let b = window.last else { return false }
        return b.start.timeIntervalSince(a.start) <= Double(window.count - 1) * 60 + 30
    }

    private func wokeUp(after first: Int, in epochs: [Epoch]) -> Bool {
        let limit = epochs[first].start.addingTimeInterval(Double(rejectLookAheadMinutes) * 60)
        var run = 0
        for epoch in epochs[(first + windowMinutes)...] {
            if epoch.start > limit { break }
            run = epoch.activity >= stillThreshold ? run + 1 : 0
            if run >= rejectAwakeRunMinutes { return true }
        }
        return false
    }
}
