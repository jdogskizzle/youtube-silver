import AVFoundation
import SwiftUI

@main
struct SilverApp: App {
    @StateObject private var stores = Stores()

    init() {
        // Play sound even when the ringer switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup { RootView().stores(stores) }
    }
}
