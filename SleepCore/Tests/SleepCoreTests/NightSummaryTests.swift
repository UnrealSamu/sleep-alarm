import XCTest
@testable import SleepCore

final class NightSummaryTests: XCTestCase {
    private let onset = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minute: Int) -> Date { onset.addingTimeInterval(Double(minute) * 60) }

    private func walk(_ minute: Int, minutes: Int = 5) -> DateInterval {
        DateInterval(start: at(minute), duration: Double(minutes) * 60)
    }

    /// Still from the onset to `end`, except for the active minutes.
    private func night(_ end: Int, active: [Range<Int>], rest: Double = 0.008) -> [Epoch] {
        (0..<end).map { n in
            Epoch(start: at(n), activity: active.contains { $0.contains(n) } ? 0.2 : rest,
                  posture: Posture(x: 0, y: 0, z: -1), peak: 0)
        }
    }

    private func period(_ epochs: [Epoch]) -> DateInterval? { RiseFinder().activePeriod(in: epochs, onset: onset) }

    func testStillNightHasNoPeriod() {
        XCTAssertNil(period(night(480, active: [])))
    }

    func testShortTripIsNotAMorning() {
        XCTAssertNil(period(night(300, active: [240..<248])))
    }

    func testMorningWithShortPausesIsOnePeriod() {
        let found = period(night(430, active: [400..<410, 414..<430]))
        XCTAssertEqual(found?.start, at(400))
        XCTAssertEqual(found?.end, at(430))
    }

    func testGoingBackToBedCancelsThePeriod() {
        XCTAssertNil(period(night(300, active: [240..<260])))
    }

    func testAnotherMorningAfterGoingBackToBed() {
        XCTAssertEqual(period(night(440, active: [240..<260, 420..<440]))?.start, at(420))
    }

    func testWatchLeftOnATableIsNotGoingBackToBed() {
        var epochs = night(420, active: [400..<420])
        epochs += (420..<460).map { Epoch(start: at($0), activity: 0.001) }
        XCTAssertEqual(period(epochs)?.start, at(400))
    }

    func testTooSoonAfterTheOnset() {
        XCTAssertNil(period(night(120, active: [100..<120])))
    }

    func testPiecesCoverThePeriod() {
        let pieces = RiseFinder().pieces(of: DateInterval(start: at(0), duration: 12 * 60))
        XCTAssertEqual(pieces.map(\.duration), [300, 300, 120])
        XCTAssertEqual(RiseFinder().pieces(of: DateInterval(start: at(0), duration: 5 * 3600)).count, 24)
    }

    func testRiseNeedsMoreThanThereAndBack() {
        let finder = RiseFinder()
        XCTAssertNil(finder.rise(walks: []))
        XCTAssertNil(finder.rise(walks: [walk(400), walk(415)]))
        XCTAssertNil(finder.rise(walks: [walk(400, minutes: 1), walk(402, minutes: 1), walk(404, minutes: 1)]))
        XCTAssertEqual(finder.rise(walks: [walk(400), walk(405), walk(415)]), at(400))
    }

    func testSummary() {
        let epochs = night(540, active: [240..<242, 246..<248, 400..<401, 510..<540])
        let summary = NightSummary(
            onset: onset, end: at(510), epochs: epochs, walks: [walk(240, minutes: 2), walk(246, minutes: 2), walk(510)])
        XCTAssertEqual(summary.minutes, 510)
        // There and back count once, and the final rise not at all.
        XCTAssertEqual(summary.details?.ups, [at(240)])
        XCTAssertEqual(summary.details?.turns, 0)
        XCTAssertEqual(summary.details?.longestStill, 240 * 60)
    }
}
