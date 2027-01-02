import XCTest
@testable import SleepCore

final class RingAgainTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_878_499)

    private func scheduled(after id: UUID, isTest: Bool = false, previous: RingAgain? = nil) -> RingAgain? {
        var again = RingAgain.next(after: id, isTest: isTest, previous: previous, now: now)
        again?.ringID = UUID()
        return again
    }

    func testRingsFiveMinutesAfterTheStop() throws {
        let again = try XCTUnwrap(scheduled(after: UUID()))
        XCTAssertEqual(again.ringsAt.timeIntervalSince(now), 300)
        XCTAssertTrue(again.isPending(now: now.addingTimeInterval(299)))
        XCTAssertFalse(again.isPending(now: now.addingTimeInterval(300)))
    }

    func testAtMostThreeTimes() throws {
        var again = try XCTUnwrap(scheduled(after: UUID()))
        for count in 2...3 {
            again = try XCTUnwrap(scheduled(after: XCTUnwrap(again.ringID), previous: again))
            XCTAssertEqual(again.count, count)
        }
        XCTAssertNil(scheduled(after: try XCTUnwrap(again.ringID), previous: again))
    }

    func testTheTestRingsAgainOnce() throws {
        let again = try XCTUnwrap(scheduled(after: UUID(), isTest: true))
        XCTAssertNil(scheduled(after: try XCTUnwrap(again.ringID), previous: again))
    }

    /// Also after it was cancelled because the user is up.
    func testTheSameStopCountsOnce() throws {
        let id = UUID()
        var again = try XCTUnwrap(scheduled(after: id))
        XCTAssertNil(scheduled(after: id, previous: again))
        again.ringID = nil
        XCTAssertNil(scheduled(after: id, previous: again))
    }

    func testANewNightStartsFromOne() throws {
        let old = try XCTUnwrap(scheduled(after: UUID()))
        XCTAssertEqual(scheduled(after: UUID(), previous: old)?.count, 1)
    }

    func testOnlyEnoughStepsAfterThisStopMeanUp() throws {
        let again = try XCTUnwrap(scheduled(after: UUID()))
        XCTAssertTrue(again.isUp(steps: 20, since: now))
        XCTAssertFalse(again.isUp(steps: 19, since: now))
        XCTAssertFalse(again.isUp(steps: 500, since: now.addingTimeInterval(-300)))
    }
}
