import Foundation

/// One minute of wrist movement. `activity` is the standard deviation of the
/// acceleration magnitude in that minute, in g.
public struct Epoch: Codable, Equatable, Sendable {
    public let start: Date
    public let activity: Double

    public init(start: Date, activity: Double) {
        self.start = start
        self.activity = activity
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
    public func onset(in epochs: [Epoch]) -> Date? {
        guard epochs.count >= windowMinutes else { return nil }
        for first in 0...(epochs.count - windowMinutes) {
            let window = epochs[first..<(first + windowMinutes)]
            guard epochs[first].activity < stillThreshold,
                  isContiguous(window),
                  window.contains(where: { $0.activity >= offWristThreshold })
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
