import XCTest
@testable import SleepCore

final class MoveFinderTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let faceUp = Posture(x: 0, y: 0, z: -1)
    private let onSide = Posture(x: 0, y: 1, z: 0)

    private func minute(_ n: Int, _ posture: Posture?, activity: Double = 0.008, peak: Int = 0) -> Epoch {
        Epoch(start: start.addingTimeInterval(Double(n) * 60), activity: activity, posture: posture, peak: peak)
    }

    private func kinds(_ epochs: [Epoch], walks: [DateInterval] = []) -> [NightMove.Kind] {
        MoveFinder().moves(in: epochs, walks: walks).map(\.kind)
    }

    func testAngles() {
        XCTAssertEqual(faceUp.tilt, 0)
        XCTAssertEqual(faceUp.roll, 0)
        XCTAssertEqual(onSide.roll, 90)
        XCTAssertEqual(Posture(x: -1, y: 0, z: 0).tilt, 90)
        XCTAssertEqual(faceUp.angle(to: onSide), 90, accuracy: 0.01)
    }

    func testStillNightHasNoMoves() {
        XCTAssertEqual(kinds((0..<60).map { minute($0, faceUp) }), [])
    }

    func testMovingWithoutChangingPositionIsNotATurn() {
        XCTAssertEqual(kinds([minute(0, faceUp), minute(1, onSide, activity: 0.2), minute(2, faceUp)]), [])
    }

    func testNewRestingPositionIsATurn() {
        XCTAssertEqual(kinds([minute(0, faceUp), minute(1, faceUp, activity: 0.2), minute(2, onSide)]), [.turn])
    }

    /// The minute of the turn mixes both positions: still one turn.
    func testTurnAcrossTwoMinutesCountsOnce() {
        let mixed = Posture(x: 0, y: 0.7, z: -0.7)
        XCTAssertEqual(kinds([minute(0, faceUp), minute(1, mixed), minute(2, onSide), minute(3, onSide)]), [.turn])
    }

    func testTurningBackLaterCountsAgain() {
        let epochs = (0..<10).map { minute($0, faceUp) } + (10..<20).map { minute($0, onSide) }
            + (20..<30).map { minute($0, faceUp) }
        XCTAssertEqual(kinds(epochs), [.turn, .turn])
    }

    func testRaisedArm() {
        let epochs = [minute(0, faceUp), minute(1, faceUp, activity: 0.1, peak: 70), minute(2, faceUp)]
        let moves = MoveFinder().moves(in: epochs)
        XCTAssertEqual(moves.map(\.kind), [.lift])
        XCTAssertEqual(moves.first?.tilt, 70)
    }

    func testGettingUpIsNotAlsoATurn() {
        let epochs = [minute(0, faceUp), minute(1, faceUp, activity: 0.3, peak: 80),
                      minute(2, faceUp, activity: 0.3), minute(3, onSide), minute(4, onSide)]
        let stretches = MoveFinder().activeStretches(in: epochs)
        XCTAssertEqual(stretches.count, 1)
        XCTAssertEqual(stretches.first?.duration, 120)
        XCTAssertEqual(kinds(epochs, walks: stretches), [.up])
    }

    /// Minutes saved before version 0.14 have no position.
    func testReadsMinutesOfOlderVersions() throws {
        let old = try JSONDecoder().decode(Epoch.self, from: Data(#"{"start":0,"activity":0.01}"#.utf8))
        XCTAssertNil(old.posture)
        XCTAssertEqual(kinds([old, minute(0, faceUp)]), [])
    }
}
