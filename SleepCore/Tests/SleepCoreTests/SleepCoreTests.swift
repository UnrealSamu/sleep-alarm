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
        XCTAssertNil(OnsetDetector().onset(in: epochs(date(1, 23), [(120, 0.001)])))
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

    func testManualAlarmWins() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 7), manual: true)
        let decision = planner.decide(onset: date(2, 1), duration: duration, state: state, now: date(2, 3))
        XCTAssertEqual(decision, .ignore(reason: "sveglia manuale per questa notte"))
    }

    func testAlreadyRungAlarmIsNotRearmed() {
        let planner = AlarmPlanner(calendar: calendar)
        let state = NightState(nightKey: "2027-01-01", alarmDate: date(2, 8))
        let decision = planner.decide(onset: date(2, 1), duration: duration, state: state, now: date(2, 8, 30))
        XCTAssertEqual(decision, .ignore(reason: "la sveglia di questa notte è già suonata"))
    }

    func testNightKeyAndWindow() {
        let planner = AlarmPlanner(calendar: calendar)
        XCTAssertEqual(planner.nightKey(for: date(2, 1)), "2027-01-01")
        XCTAssertEqual(planner.windowStart(now: date(2, 3)), date(1, 20))
        XCTAssertEqual(planner.windowStart(now: date(2, 21)), date(2, 20))
    }
}
