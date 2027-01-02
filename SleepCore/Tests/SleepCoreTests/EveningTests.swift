import XCTest
@testable import SleepCore

/// Evenings that version 0.19 got wrong, or that must stay right. The levels are like those
/// of the real logs: 0.0006 g on a table, medians of 0.0009-0.0030 g asleep and of
/// 0.034-0.118 g awake, nothing recorded on the charger.
final class EveningTests: XCTestCase {
    private let asleep = [0.0019, 0.0012, 0.0026, 0.0016, 0.0009, 0.0021, 0.0017, 0.0014, 0.0030, 0.0060]
    private let awake = [0.06], up = [0.12], table = [0.0006], charger: [Double] = []

    private func at(_ minute: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60) }

    private func epochs(_ blocks: [(minutes: Int, levels: [Double])]) -> [Epoch] {
        var minute = 0, result: [Epoch] = []
        for block in blocks {
            for n in 0..<block.minutes where !block.levels.isEmpty {
                result.append(Epoch(start: at(minute + n), activity: block.levels[n % block.levels.count]))
            }
            minute += block.minutes
        }
        return result
    }

    /// The minute the night begins.
    private func onset(_ epochs: [Epoch], _ checks: [(minute: Int, charging: Bool, level: Int)] = []) -> Int? {
        let checks = checks.map { BatteryCheck(date: at($0.minute), charging: $0.charging, level: $0.level) }
        return OnsetDetector().onset(in: epochs, charging: ChargeFinder().charges(in: epochs, checks: checks))
            .map { Int($0.timeIntervalSince(at(0)) / 60) }
    }

    // MARK: asleep soon after the charger

    /// The eight minutes out of bed were taken for the moment the watch was put on.
    func testWornThreeMinutesBeforeSleep() {
        let night = epochs([(60, awake), (60, charger), (3, up), (170, asleep), (8, up), (120, asleep)])
        XCTAssertEqual(onset(night, [(90, true, 60), (130, false, 80), (300, false, 75)]), 123)
    }

    /// Half an hour up at night is not the moment it was put on either.
    func testWornThreeMinutesBeforeSleepThenUpForHalfAnHour() {
        let night = epochs([(60, awake), (60, charger), (3, up), (120, asleep), (30, up), (200, asleep)])
        XCTAssertEqual(onset(night, [(90, true, 60), (130, false, 80)]), 123)
    }

    func testShortChargeThenSleep() {
        let night = epochs([(60, awake), (15, charger), (12, up), (100, asleep), (8, up), (120, asleep)])
        XCTAssertEqual(onset(night, [(55, false, 40), (100, false, 55)]), 87)
    }

    /// The level moves in steps of 5: a step while the watch is worn is not a charge.
    func testLevelJumpIsNotACharge() {
        let night = epochs([(60, awake), (200, asleep)])
        XCTAssertEqual(onset(night, [(50, false, 75), (100, false, 80)]), 60)
    }

    // MARK: still before the night

    func testDozeBeforeTheCharger() {
        let night = epochs([(30, awake), (30, asleep), (10, awake), (100, charger), (90, awake), (200, asleep)])
        XCTAssertEqual(onset(night, [(65, false, 40), (100, true, 60), (180, false, 80)]), 260)
    }

    /// Only the charge tells that the wearer was awake.
    func testDozeThenChargerThenBed() {
        let night = epochs([(30, awake), (30, asleep), (10, awake), (100, charger), (3, up), (200, asleep)])
        XCTAssertEqual(onset(night, [(65, false, 40), (100, true, 60), (190, false, 80)]), 173)
    }

    /// An hour and forty minutes still before the television, the charger only later.
    func testLongRestBeforeTheCharger() {
        let night = epochs([(30, awake), (100, asleep), (45, awake), (90, charger), (90, awake), (200, asleep)])
        XCTAssertEqual(onset(night, [(150, false, 40), (200, true, 60), (280, false, 80)]), 355)
    }

    /// Two hours awake after a doze, but never 15 active minutes in a row.
    func testDozeBeforeAQuietEvening() {
        let quiet = [Double](repeating: 0.06, count: 13) + [0.015]
        XCTAssertEqual(onset(epochs([(30, awake), (30, asleep), (120, quiet), (200, asleep)])), 180)
    }

    // MARK: nobody wears it

    func testPickedUpFromATable() {
        XCTAssertNil(onset(epochs([(60, table), (3, up)])))
    }

    /// Someone works at the desk where the watch lies: it moves as much as a sleeping wrist.
    func testDeskAfterTheCharger() {
        let night = epochs([(30, awake), (60, charger), (2, up), (60, asleep), (90, awake), (200, asleep)])
        XCTAssertEqual(onset(night, [(60, true, 60), (100, false, 80)]), 242)
    }

    // MARK: what must not move the onset

    func testFourteenMinutesUpKeepTheOnset() {
        XCTAssertEqual(onset(epochs([(60, awake), (40, asleep), (14, up), (200, asleep)])), 60)
    }

    /// Without one lively minute: found 41 minutes later.
    func testStillFromTheFirstMinute() {
        XCTAssertEqual(onset(epochs([(60, awake), (60, Array(asleep.dropLast())), (1, [0.006]), (60, asleep)])), 60)
    }

    func testShortChargeAtNightKeepsTheOnset() {
        let night = epochs([(60, awake), (120, asleep), (20, charger), (3, up), (200, asleep)])
        XCTAssertEqual(onset(night, [(170, false, 40), (190, true, 50), (210, false, 60)]), 60)
    }

    /// Whoever takes the watch off at night may go on sleeping without it.
    func testLeftOnTheChargerAtNight() {
        let night = epochs([(60, awake), (40, asleep), (3, up), (200, charger)])
        XCTAssertEqual(onset(night, [(50, false, 40), (150, true, 60), (290, true, 80)]), 60)
    }
}
