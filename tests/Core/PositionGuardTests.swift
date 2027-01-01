import XCTest
@testable import SilverCore

final class PositionGuardTests: XCTestCase {
    private var positions = PositionGuard()
    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    private func check(_ time: Double, waiting: Bool = false, loads: Int, last: Double) -> PositionGuard.Verdict {
        positions.check(time: time, isWaiting: waiting, loads: loads, last: last, duration: 600, now: now)
    }

    override func setUp() { positions = PositionGuard() }

    func testOrdinaryPlayingAndRewinding() {
        XCTAssertEqual(check(100, loads: 3, last: 0), .fine)
        XCTAssertEqual(check(101, loads: 3, last: 100), .fine)
        XCTAssertEqual(check(0, loads: 3, last: 101), .fine, "Rewinding loads nothing")
    }

    func testAVideoLoadedAgainWhilePaused() {
        XCTAssertEqual(check(300, waiting: true, loads: 1, last: 300), .fine)
        XCTAssertEqual(check(0, waiting: true, loads: 2, last: 300), .hold(300))
        XCTAssertEqual(check(0.2, loads: 2, last: 300), .seek(300))
        now += 0.3
        XCTAssertEqual(check(0.5, loads: 2, last: 300), .hold(300), "It takes a moment to get there")
        XCTAssertEqual(check(300, loads: 2, last: 300), .fine)
        XCTAssertEqual(check(10, loads: 2, last: 300), .fine, "Only once per load")
    }

    func testGivesUpIfItCannotGetThere() {
        XCTAssertEqual(check(300, loads: 1, last: 300), .fine)
        for _ in 0..<3 {
            XCTAssertEqual(check(1, loads: 2, last: 300), .seek(300))
            now += 3
        }
        XCTAssertEqual(check(9, loads: 2, last: 300), .fine)
    }

    func testStartingOver() {
        XCTAssertEqual(check(598, loads: 1, last: 597), .fine)
        XCTAssertEqual(check(0, loads: 2, last: 598), .fine, "Playing it again from the start")
        XCTAssertEqual(check(200, loads: 2, last: 199), .fine)
        XCTAssertEqual(check(0, waiting: true, loads: 3, last: 200), .hold(200))
        positions.moved()
        XCTAssertEqual(check(40, loads: 3, last: 40), .fine)
    }
}
