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
        XCTAssertTrue(trace.text.contains("-15s: 0/?, -10s: 0/0°, -5s: 100/90°, +0s: ?"), trace.text)
    }

    func testSamplesOutsideTheWindowAreIgnored() {
        var trace = StopTrace()
        trace.add(offset: -40.1, x: 0, y: 0, z: 1)
        trace.add(offset: 40, x: 0, y: 0, z: 1)
        XCTAssertTrue(trace.isEmpty)
        XCTAssertTrue(trace.text.hasPrefix("-40s: ?, -35s: ?"))
    }
}
