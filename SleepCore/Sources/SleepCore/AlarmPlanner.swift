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
    public var manual: Bool

    public init(nightKey: String, alarmDate: Date? = nil, manual: Bool = false) {
        self.nightKey = nightKey
        self.alarmDate = alarmDate
        self.manual = manual
    }
}

public struct AlarmPlanner: Sendable {
    public var calendar: Calendar
    public var minimumChange: TimeInterval = 120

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

    public func decide(onset: Date, duration: TimeInterval, state: NightState?, now: Date) -> AlarmDecision {
        if now.timeIntervalSince(onset) > 20 * 3600 {
            return .ignore(reason: "dato di una notte precedente")
        }
        let target = onset.addingTimeInterval(duration)
        if let state, state.nightKey == nightKey(for: onset) {
            if state.manual { return .ignore(reason: "sveglia manuale per questa notte") }
            if let current = state.alarmDate {
                if current <= now { return .ignore(reason: "la sveglia di questa notte è già suonata") }
                if abs(current.timeIntervalSince(target)) < minimumChange { return .keep }
            }
        }
        if target <= now { return .tooLate(target: target) }
        return .schedule(target)
    }
}
