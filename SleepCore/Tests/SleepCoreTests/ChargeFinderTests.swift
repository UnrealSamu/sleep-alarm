import XCTest
@testable import SleepCore

final class ChargeFinderTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let awake = 0.1, asleep = 0.008, table = 0.0006

    private func at(_ minute: Int) -> Date { start.addingTimeInterval(Double(minute) * 60) }

    private func epochs(_ blocks: [(minutes: Int, activity: Double)]) -> [Epoch] {
        blocks.flatMap { [Double](repeating: $0.activity, count: $0.minutes) }
            .enumerated().map { Epoch(start: at($0), activity: $1) }
    }

    private func check(_ minute: Int, _ charging: Bool, _ level: Int = 50) -> BatteryCheck {
        BatteryCheck(date: at(minute).addingTimeInterval(20), charging: charging, level: level)
    }

    private func onset(_ epochs: [Epoch], _ checks: [BatteryCheck]) -> Date? {
        OnsetDetector().onset(in: epochs, charging: ChargeFinder().charges(in: epochs, checks: checks))
    }

    /// On the charger from 10 to 70, asleep at 80.
    private var evening: [(minutes: Int, activity: Double)] { [(10, awake), (60, table), (10, awake), (300, asleep)] }

    func testChargeIsNotSleep() {
        let night = epochs(evening)
        XCTAssertEqual(onset(night, [check(5, false), check(30, true), check(90, false)]), at(80))
    }

    /// The app may not wake up again for hours.
    func testOneCheckOnTheChargerIsEnough() {
        XCTAssertEqual(onset(epochs(evening), [check(30, true), check(375, false)]), at(80))
    }

    /// On the charger nothing is recorded. Without the charge, the doze before it is the onset.
    func testChargeSeenOnlyFromTheLevel() {
        let night = epochs([(10, awake), (30, asleep), (60, table), (10, awake), (300, asleep)])
            .filter { !(at(40)..<at(100)).contains($0.start) }
        XCTAssertEqual(onset(night, [check(5, false, 40), check(200, false, 80)]), at(110))
        XCTAssertEqual(onset(night, [check(5, false, 40), check(200, false, 40)]), at(10))
    }

    func testBumpOnTheChargerIsNotTheEnd() {
        let night = epochs([(10, awake), (30, table), (1, awake), (29, table), (10, awake), (300, asleep)])
        XCTAssertEqual(onset(night, [check(20, true), check(375, false)]), at(80))
        XCTAssertEqual(onset(night, [check(5, false), check(60, true), check(375, false)]), at(80))
    }

    /// Fully charged, left on a table for 40 minutes, worn just before going to bed.
    func testOffTheChargerButNotYetWorn() {
        let night = epochs([(10, awake), (60, table), (2, awake), (1, 0.01), (40, table), (3, awake), (300, asleep)])
        XCTAssertEqual(onset(night, [check(5, false, 40), check(30, true, 100), check(80, false, 100)]), at(116))
        XCTAssertEqual(onset(night, [check(30, true, 100), check(410, false, 80)]), at(116))
    }

    /// Worn and straight to bed, almost without moving.
    func testWornJustBeforeSleeping() {
        let night = epochs([(10, awake), (100, table), (2, awake), (300, asleep)])
        XCTAssertEqual(onset(night, [check(5, false), check(100, true, 100), check(115, false, 100)]), at(112))
    }

    func testStillOnTheCharger() {
        XCTAssertNil(onset(epochs([(10, awake), (30, table), (1, awake), (60, table)]), [check(20, true), check(100, true)]))
    }

    func testChargeInTheMorningKeepsTheOnset() {
        let night = epochs([(30, awake), (300, asleep), (5, awake), (60, table)])
        XCTAssertEqual(onset(night, [check(5, false), check(360, true)]), at(30))
    }

    /// Turning over in bed must not move the onset, with or without a charge before.
    func testMovesAfterTheChargeKeepTheOnset() {
        let night = epochs([(10, awake), (60, table), (10, awake), (60, asleep), (2, awake), (200, asleep)])
        XCTAssertEqual(onset(night, [check(30, true), check(335, false)]), at(80))
        XCTAssertEqual(onset(epochs([(30, awake), (300, asleep)]), [check(5, false, 60), check(300, false, 50)]), at(30))
    }
}
