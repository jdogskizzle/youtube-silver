import XCTest
@testable import SilverCore

final class TapSkipperTests: XCTestCase {
    private func counts(_ taps: [(TapSkipper.Side?, Double)]) -> [Int] {
        var skipper = TapSkipper()
        return taps.map { skipper.tap($0.0, at: Date(timeIntervalSinceReferenceDate: $0.1)) }
    }

    func testTaps() {
        XCTAssertEqual(counts([(.back, 0), (.back, 0.2), (.back, 0.8), (.back, 1.4)]), [0, 1, 2, 3])
        XCTAssertEqual(counts([(.back, 0), (.back, 0.5)]), [0, 0], "Two slow taps")
        XCTAssertEqual(counts([(.back, 0), (.back, 0.2), (.forward, 0.4), (.forward, 0.6)]), [0, 1, 0, 1])
        XCTAssertEqual(counts([(nil, 0), (nil, 0.1)]), [0, 0], "The middle never skips")
        XCTAssertEqual(counts([(.forward, 0), (.forward, 0.2), (.forward, 1.5)]), [0, 1, 0])
    }
}
