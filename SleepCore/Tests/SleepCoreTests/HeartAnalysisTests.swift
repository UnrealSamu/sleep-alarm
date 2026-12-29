import XCTest
@testable import SleepCore

final class HeartAnalysisTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// One sample every 5 minutes.
    private func samples(_ values: [Double]) -> [HeartSample] {
        values.enumerated().map { HeartSample(date: start.addingTimeInterval(Double($0) * 300), value: $1) }
    }

    private func night(movement: Double, heart: Double?, apple: Double?,
                       samples: Int = 60) -> HeartNight {
        func at(_ minutes: Double?) -> Date? { minutes.map { start.addingTimeInterval($0 * 60) } }
        return HeartNight(id: "n", movement: at(movement)!, heart: at(heart), apple: at(apple),
                          samples: samples, longestGap: 600)
    }

    func testFindsTheDrop() {
        let awake = [Double](repeating: 71, count: 24)
        let asleep = [Double](repeating: 55, count: 40)
        let expected = start.addingTimeInterval(24 * 300)
        XCTAssertEqual(HeartAnalysis.onset(in: samples(awake + asleep)), expected)
    }

    func testNoDropNoOnset() {
        let flat = [Double](repeating: 60, count: 60)
        let rising: [Double] = (0..<60).map { (index: Int) -> Double in 50 + Double(index) / 2 }
        XCTAssertNil(HeartAnalysis.onset(in: samples(flat)))
        XCTAssertNil(HeartAnalysis.onset(in: samples(rising)))
        XCTAssertNil(HeartAnalysis.onset(in: samples([70, 50])))
        XCTAssertNil(HeartAnalysis.onset(in: []))
    }

    func testVerdicts() {
        XCTAssertEqual(night(movement: 5, heart: 40, apple: 0).verdict, .notNeeded)
        XCTAssertEqual(night(movement: -60, heart: 5, apple: 0).verdict, .helps)
        XCTAssertEqual(night(movement: -30, heart: 25, apple: 0).verdict, .noHelp)
        XCTAssertEqual(night(movement: -60, heart: nil, apple: 0).verdict, .noHelp)
        XCTAssertEqual(night(movement: -60, heart: 5, apple: 0, samples: 5).verdict, .fewData)
        XCTAssertEqual(night(movement: 0, heart: 0, apple: nil).verdict, .noReference)
    }
}
