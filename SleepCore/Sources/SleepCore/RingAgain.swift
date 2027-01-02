import Foundation

/// The user may stop the alarm without really waking up. So after every stop it is set
/// again a little later, and cancelled only by a proof that the user is up. The Watch
/// often answers too late: then it rings once too much, never once too little.
public struct RingAgain: Codable, Equatable, Sendable {
    public static let delay: TimeInterval = 5 * 60
    /// Like the summary of the night: fewer may be arms moving in bed.
    public static let stepsWhenUp = 20

    /// The alarm that was stopped.
    public var stoppedID: UUID
    public var stoppedAt: Date
    public var ringsAt: Date
    /// The alarm that will ring; nil until iOS accepts it and after it is cancelled.
    public var ringID: UUID?
    public var count: Int
    public var isTest: Bool

    /// Nil when it must not ring again: enough times already, or a stop told twice.
    public static func next(after stopped: UUID, isTest: Bool, previous: RingAgain?, now: Date) -> RingAgain? {
        if previous?.stoppedID == stopped { return nil }
        var count = 1
        var isTest = isTest
        if let previous, previous.ringID == stopped {
            count = previous.count + 1
            isTest = previous.isTest
        }
        guard count <= (isTest ? 1 : 3) else { return nil }
        return RingAgain(
            stoppedID: stopped, stoppedAt: now, ringsAt: now.addingTimeInterval(delay),
            ringID: nil, count: count, isTest: isTest)
    }

    public func isPending(now: Date) -> Bool { ringID != nil && ringsAt > now }

    /// `since` is the stop the steps were counted from: an old answer proves nothing.
    public func isUp(steps: Int, since: Date) -> Bool {
        steps >= Self.stepsWhenUp && abs(since.timeIntervalSince(stoppedAt)) < 1
    }
}
