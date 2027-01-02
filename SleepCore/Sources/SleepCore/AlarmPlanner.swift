import Foundation

public enum AlarmDecision: Equatable, Sendable {
    case schedule(Date)
    case keep
    case tooLate(target: Date)
    case ignore(reason: String)
}

public struct NightState: Codable, Equatable, Sendable {
    public var nightKey: String
    public var alarmDate: Date?
    /// The user deleted the alarm of this night: it must not come back.
    /// Optional, so that data saved by older versions can still be read.
    public var cancelled: Bool?
    /// What the alarm was set for. Nil too when saved by older versions.
    public var onset: Date?

    public init(nightKey: String, alarmDate: Date? = nil, cancelled: Bool? = nil, onset: Date? = nil) {
        self.nightKey = nightKey
        self.alarmDate = alarmDate
        self.cancelled = cancelled
        self.onset = onset
    }
}

public struct AlarmPlanner: Sendable {
    public var calendar: Calendar
    public var minimumChange: TimeInterval = 120
    /// The detector can reject an onset by looking at the 90 minutes after it. A charge can
    /// reject it later too: that is why every automation asks the Watch at least once.
    public var settledAfter: TimeInterval = 2 * 3600
    /// An alarm that rang earlier than this was set for a doze: the night still needs its own.
    public var wrongBy: TimeInterval = 3600
    /// An onset is only looked for in the 12 hours from 20:00 to 8:00.
    public static let windowLength: TimeInterval = 12 * 3600

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Nights run noon to noon and are named after the evening they begin.
    public func nightKey(for date: Date) -> String {
        let shifted = date.addingTimeInterval(-12 * 3600)
        let c = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The most recent 20:00 at or before `now`.
    public func windowStart(now: Date) -> Date {
        let today = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: now) ?? now
        if today <= now { return today }
        return calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    /// The night that ended this morning, from 8:00 to 20:00; nil during the night.
    public func finishedNight(now: Date) -> String? {
        let start = windowStart(now: now)
        return now.timeIntervalSince(start) >= Self.windowLength ? nightKey(for: start) : nil
    }

    /// True when nothing can change the alarm any more. What counts is how far the
    /// movement was read (`upTo`), not how long ago the onset was.
    public func isSettled(onset: Date?, upTo: Date?, alarm: Date?, duration: TimeInterval, now: Date) -> Bool {
        guard let onset, let upTo, let alarm, alarm > now else { return false }
        return upTo.timeIntervalSince(onset) > settledAfter
            && abs(alarm.timeIntervalSince(onset.addingTimeInterval(duration))) < minimumChange
    }

    public func decide(onset: Date, duration: TimeInterval, state: NightState?, now: Date) -> AlarmDecision {
        if now.timeIntervalSince(onset) > 20 * 3600 {
            return .ignore(reason: "dato di una notte precedente")
        }
        let target = onset.addingTimeInterval(duration)
        if let state, state.nightKey == nightKey(for: onset) {
            if state.cancelled == true { return .ignore(reason: "la sveglia di questa notte è stata cancellata") }
            if let current = state.alarmDate {
                if current > now {
                    if abs(current.timeIntervalSince(target)) < minimumChange { return .keep }
                } else if onset.timeIntervalSince(state.onset ?? onset) < wrongBy {
                    return .ignore(reason: "la sveglia di questa notte è già suonata")
                }
            }
        }
        if target <= now { return .tooLate(target: target) }
        return .schedule(target)
    }
}
