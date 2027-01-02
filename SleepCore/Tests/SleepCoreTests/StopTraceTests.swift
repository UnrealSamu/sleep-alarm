import XCTest
@testable import SleepCore

final class StopTraceTests: XCTestCase {
    func testStillThenTurnedBeforeTheStop() {
        var trace = StopTrace()
        for i in 0..<400 { // 50 a second from -12 s to -4 s
            let offset = -12 + Double(i) / 50
            if offset < -5 { trace.add(offset: offset, x: 0, y: 0, z: 1) }
            else { trace.add(offset: offset, x: i.isMultiple(of: 2) ? 1.1 : 0.9, y: 0, z: 0) }
        }
        XCTAssertFalse(trace.isEmpty)
        XCTAssertTrue(trace.text.contains("-15s: 0/?/0°, -10s: 0/0°/0°, -5s: 100/90°/90°, +0s: ?"), trace.text)
    }

    /// There and back in a second: the mean of the step hardly turns.
    func testFlickOfTheWrist() {
        var trace = StopTrace()
        for i in 0..<500 { // 50 a second from -10 s to 0 s
            let offset = -10 + Double(i) / 50
            let turned = offset >= -3 && offset < -2
            trace.add(offset: offset, x: turned ? 1 : 0, y: 0, z: turned ? 0 : 1)
        }
        XCTAssertTrue(trace.text.contains("-10s: 0/?/0°, -5s: 0/14°/90°"), trace.text)
    }

    /// Reaching for the iPhone turns the arm as much, but slowly.
    func testSlowTurnIsNotAFlick() {
        var trace = StopTrace()
        for i in 0..<500 {
            let angle = max(0, Double(i) / 250 - 1) * .pi / 2
            trace.add(offset: -10 + Double(i) / 50, x: sin(angle), y: 0, z: cos(angle))
        }
        XCTAssertTrue(trace.text.contains("-5s: 0/45°/9°"), trace.text)
    }

    func testSamplesOutsideTheWindowAreIgnored() {
        var trace = StopTrace()
        trace.add(offset: -40.1, x: 0, y: 0, z: 1)
        trace.add(offset: 40, x: 0, y: 0, z: 1)
        XCTAssertTrue(trace.isEmpty)
        XCTAssertTrue(trace.text.hasPrefix("-40s: ?, -35s: ?"))
    }
}
