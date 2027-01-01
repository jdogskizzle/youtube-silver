import Foundation

/// Tells double taps on the sides of the video from single ones. Every tap
/// after the second skips once more.
struct TapSkipper {
    enum Side: Double { case back = -1, forward = 1 }

    /// How long a tap waits to become a double one.
    static let wait: TimeInterval = 0.28

    private var last: (side: Side?, time: Date)?
    private var count = 0

    /// Returns how many times to have skipped by now, or 0 for a single tap.
    mutating func tap(_ side: Side?, at now: Date) -> Int {
        let limit = count > 0 ? 0.8 : Self.wait
        if let side = side, let last = last, last.side == side, now.timeIntervalSince(last.time) < limit {
            count += 1
        } else {
            count = 0
        }
        last = (side, now)
        return count
    }
}
