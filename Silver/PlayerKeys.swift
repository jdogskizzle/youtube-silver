import Foundation

extension Player {
    /// The keys that YouTube's own site has too. Returns whether it is one.
    func press(_ key: String) -> Bool {
        let duration = playback.state.duration, rate = playback.state.rate
        switch key {
        case "k": togglePlay()
        case "j": skip(-1)
        case "l": skip(1)
        case "m": toggleMute()
        case "c": toggleCaptions()
        case "<": setRate(max(0.25, rate - 0.25))
        case ">": setRate(min(2, rate + 0.25))
        default:
            guard duration > 0, key.count == 1, let tenth = Int(key) else { return false }
            seek(to: duration * Double(tenth) / 10)
        }
        return true
    }
}
