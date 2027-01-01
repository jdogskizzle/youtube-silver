import Foundation

/// Notices when YouTube's player loads the video again by itself, which starts
/// it over, so that the beginning is not taken for how far it was watched.
struct PositionGuard {
    enum Verdict: Equatable {
        case fine
        /// Not where the video belongs. It is at the given position instead.
        case hold(Double)
        /// As above, and it has to be sent there.
        case seek(Double)
    }

    private var loads: Int?
    private var expected: Double?
    private var asked: Date?
    private var tries = 0

    /// - Parameters:
    ///   - loads: how often the page's video was loaded so far.
    ///   - last: the position known before this one.
    mutating func check(
        time: Double, isWaiting: Bool, loads: Int, last: Double, duration: Double, now: Date = Date()
    ) -> Verdict {
        if let known = self.loads, known != loads, expected == nil, last > 5, last < duration - 10 {
            (expected, asked, tries) = (last, nil, 0)
        }
        self.loads = loads
        guard let place = expected else { return .fine }
        // YouTube may get there by itself, as after changing the quality.
        if time > place - 5 || tries == 3 && asked.map({ now.timeIntervalSince($0) > 2 }) == true {
            expected = nil
            return .fine
        }
        if isWaiting || asked.map({ now.timeIntervalSince($0) < 2 }) == true { return .hold(place) }
        asked = now
        tries += 1
        return .seek(place)
    }

    /// The person chose another position.
    mutating func moved() { expected = nil }
}
