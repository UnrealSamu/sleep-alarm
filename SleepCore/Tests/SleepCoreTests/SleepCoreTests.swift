import XCTest
@testable import SleepCore

final class SleepCoreTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Rome")!
        return c
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    private func epochs(_ start: Date, _ blocks: [(minutes: Int, activity: Double)]) -> [Epoch] {
        var time = start
        var result: [Epoch] = []
        for block in blocks {
            for _ in 0..<block.minutes {
                result.append(Epoch(start: time, activity: block.activity))
                time += 60
            }
        }
        return result
    }

    // MARK: detection

    func testFindsOnsetAfterAwakePeriod() {
        let data = epochs(date(1, 23), [(120, 0.1), (60, 0.008)])
        XCTAssertEqual(OnsetDetector().onset(in: data), date(2, 1))
    }

    func testWatchOnTableIsNotSleep() {
        XCTAssertNil(OnsetDetector().onset(in: epochs(date(1, 23), [(120, 0.0006)])))
    }

    func testDozingThenGettingUpIsRejected() {
        let data = epochs(date(1, 22), [(30, 0.008), (30, 0.1), (60, 0.008)])
        XCTAssertEqual(OnsetDetector().onset(in: data), date(1, 23))
    }

    func testShortNightWakingDoesNotMoveOnset() {
        let data = epochs(date(2, 1), [(60, 0.008), (5, 0.1), (60, 0.008)])
        XCTAssertEqual(OnsetDetector().onset(in: data), date(2, 1))
    }

    func testGapInRecordingIsNotStillness() {
        let data = epochs(date(2, 1), [(10, 0.008)]) + epochs(date(2, 3), [(10, 0.008)])
        XCTAssertNil(OnsetDetector().onset(in: data))
    }

    // MARK: planning

    private let duration: TimeInterval = 8.5 * 3600

    func testDelayedDataUsesOriginalOnset() {
        let decision = AlarmPlanner(calendar: calendar)
            .decide(onset: date(2, 1), duration: duration, state: nil, now: date(2, 3))
        XCTAssertEqual(decision, .schedule(date(2, 9, 30)))
    }

    func testTargetInThePast() {
        let decision = AlarmPlanner(calendar: calendar)
            .decide(onset: date(2, 1), duration: duration, state: nil, now: date(2, 10))
        XCTAssertEqual(decision, .tooLate(target: date(2, 9, 30)))
    }

    func testNoDuplicateForSameNight() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 9, 30))
        XCTAssertEqual(planner.decide(onset: date(2, 1, 1), duration: duration, state: state, now: date(2, 3)), .keep)
    }

    func testCancelledAlarmDoesNotComeBack() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", cancelled: true)
        let same = planner.decide(onset: date(2, 1), duration: duration, state: state, now: date(2, 3))
        XCTAssertEqual(same, .ignore(reason: "la sveglia di questa notte è stata cancellata"))
        let next = planner.decide(onset: date(3, 1), duration: duration, state: state, now: date(3, 3))
        XCTAssertEqual(next, .schedule(date(3, 9, 30)))
    }

    func testMovedOnsetMovesTheAlarm() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 9, 30))
        let decision = planner.decide(onset: date(2, 5), duration: duration, state: state, now: date(2, 6))
        XCTAssertEqual(decision, .schedule(date(2, 13, 30)))
    }

    func testOldOnsetIsIgnored() {
        let decision = AlarmPlanner(calendar: calendar)
            .decide(onset: date(2, 1), duration: duration, state: nil, now: date(2, 22))
        XCTAssertEqual(decision, .ignore(reason: "dato di una notte precedente"))
    }

    /// The state saved by version 0.10 had "manual" and no "cancelled".
    func testReadsStateOfOlderVersions() throws {
        let old = Data(#"{"nightKey":"2027-01-01","alarmDate":0,"manual":false}"#.utf8)
        let state = try JSONDecoder().decode(NightState.self, from: old)
        XCTAssertEqual(state.nightKey, "2027-01-01")
        XCTAssertNil(state.cancelled)
    }

    // MARK: settled

    func testSettledDependsOnTheDataNotOnTheClock() {
        let planner = AlarmPlanner(calendar: calendar)
        func settled(upTo: Date?, alarm: Date?, now: Date) -> Bool {
            planner.isSettled(onset: date(2, 3), upTo: upTo, alarm: alarm, duration: duration, now: now)
        }
        let alarm = date(2, 11, 30)
        // At 6:00, with movement read only up to 4:00, the onset can still be rejected.
        XCTAssertFalse(settled(upTo: date(2, 4), alarm: alarm, now: date(2, 6)))
        XCTAssertTrue(settled(upTo: date(2, 5, 57), alarm: alarm, now: date(2, 6)))
        XCTAssertFalse(settled(upTo: nil, alarm: alarm, now: date(2, 6)))
        XCTAssertFalse(settled(upTo: date(2, 5, 57), alarm: nil, now: date(2, 6)))
        // An alarm left from another onset, or already rung.
        XCTAssertFalse(settled(upTo: date(2, 5, 57), alarm: date(2, 9), now: date(2, 6)))
        XCTAssertFalse(settled(upTo: date(2, 7), alarm: alarm, now: date(2, 12)))
    }

    /// Asleep at 3:00, up from 4:30 to 5:00: true at 4:00, no longer true at 6:00.
    func testLaterDataCanRejectAnOnset() {
        let early = epochs(date(2, 3), [(57, 0.008)])
        XCTAssertEqual(OnsetDetector().onset(in: early), date(2, 3))
        let later = epochs(date(2, 3), [(60, 0.008), (30, 0.1), (60, 0.008)])
        XCTAssertEqual(OnsetDetector().onset(in: later), date(2, 4, 30))
    }

    func testFinishedNight() {
        let planner = AlarmPlanner(calendar: calendar)
        XCTAssertNil(planner.finishedNight(now: date(2, 7, 59)))
        XCTAssertEqual(planner.finishedNight(now: date(2, 8)), "2027-01-01")
        XCTAssertEqual(planner.finishedNight(now: date(2, 19, 59)), "2027-01-01")
        XCTAssertNil(planner.finishedNight(now: date(2, 20)))
    }

    func testAlreadyRungAlarmIsNotRearmed() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 8))
        let decision = planner.decide(onset: date(2, 1), duration: duration, state: state, now: date(2, 8, 30))
        XCTAssertEqual(decision, .ignore(reason: "la sveglia di questa notte è già suonata"))
    }

    /// The alarm of a doze at 20:20 rang at 4:50. The onset found later, 1:00, still counts.
    func testAlarmOfADozeDoesNotBlockTheNight() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 4, 50), onset: date(1, 20, 20))
        func decide(_ onset: Date, _ now: Date) -> AlarmDecision {
            planner.decide(onset: onset, duration: duration, state: state, now: now)
        }
        XCTAssertEqual(decide(date(2, 1), date(2, 6)), .schedule(date(2, 9, 30)))
        XCTAssertEqual(decide(date(2, 1), date(2, 10)), .tooLate(target: date(2, 9, 30)))
        // Nearly the same onset: that alarm was right.
        XCTAssertEqual(decide(date(1, 20, 50), date(2, 5)), .ignore(reason: "la sveglia di questa notte è già suonata"))
    }

    func testNightKeyAndWindow() {
        let planner = AlarmPlanner(calendar: calendar)
        XCTAssertEqual(planner.nightKey(for: date(2, 1)), "2027-01-01")
        XCTAssertEqual(planner.windowStart(now: date(2, 3)), date(1, 20))
        XCTAssertEqual(planner.windowStart(now: date(2, 21)), date(2, 20))
    }
}
