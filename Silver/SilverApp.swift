import AVFoundation
import SwiftUI

@main
struct SilverApp: App {
    @StateObject private var page: YouTubePage
    @StateObject private var player: Player
    @StateObject private var router = Router()

    init() {
        let page = YouTubePage()
        _page = StateObject(wrappedValue: page)
        _player = StateObject(wrappedValue: Player(page: page))
        // Play sound even when the ringer switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(page)
                .environmentObject(player)
                .environmentObject(router)
        }
    }
}
