import XCTest
@testable import SleepCore

final class WakeLogTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func wake(_ minutes: Double, audio: Bool = false) -> Wake {
        Wake(date: start.addingTimeInterval(minutes * 60), audio: audio, launched: false)
    }

    private func pause(_ wakes: [Wake], minutes: Double) -> Double {
        let end = start.addingTimeInterval(minutes * 60)
        return WakeLog.longestPause(wakes, from: start, to: end) / 60
    }

    func testNoWakesIsOneLongPause() {
        XCTAssertEqual(pause([], minutes: 120), 120)
    }

    func testRegularWakes() {
        XCTAssertEqual(pause([wake(10), wake(30), wake(45)], minutes: 60), 20)
    }

    func testPauseBeforeTheAudioCounts() {
        XCTAssertEqual(pause([wake(10), wake(100, audio: true)], minutes: 110), 90)
    }

    func testPauseWithinTheAudioIsLeftOut() {
        let wakes = [wake(10, audio: true), wake(100, audio: true), wake(105)]
        XCTAssertEqual(pause(wakes, minutes: 110), 10)
    }

    func testWakesOutsideTheNightAreIgnored() {
        XCTAssertEqual(pause([wake(-5), wake(20), wake(200)], minutes: 60), 40)
    }
}
