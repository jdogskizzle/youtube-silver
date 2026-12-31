import AVFoundation
import SwiftUI

@main
struct SilverApp: App {
    @StateObject private var page: YouTubePage
    @StateObject private var player: Player
    @StateObject private var settings: SettingsStore
    @StateObject private var community: CommunityData
    @StateObject private var router = Router()

    init() {
        let page = YouTubePage()
        _page = StateObject(wrappedValue: page)
        let settings = SettingsStore()
        _settings = StateObject(wrappedValue: settings)
        let community = CommunityData()
        _community = StateObject(wrappedValue: community)
        _player = StateObject(wrappedValue: Player(page: page, settings: settings, community: community))
        // Play sound even when the ringer switch is on silent.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(page)
                .environmentObject(player)
                .environmentObject(settings)
                .environmentObject(community)
                .environmentObject(router)
        }
    }
}
