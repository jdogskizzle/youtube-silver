import SwiftUI

/// Everything the screens share. Made once, when the app starts.
@MainActor
final class Stores: ObservableObject {
    let page = YouTubePage()
    let settings = SettingsStore()
    let community = CommunityData()
    let player: Player
    let router: Router
    let cloud: CloudSync
    let subscriptions: Subscriptions

    init() {
        player = Player(page: page, settings: settings, community: community)
        router = Router(page: page, player: player)
        cloud = CloudSync(player: player)
        subscriptions = Subscriptions(page: page)
    }
}

extension View {
    func stores(_ stores: Stores) -> some View {
        environmentObject(stores.page)
            .environmentObject(stores.settings)
            .environmentObject(stores.community)
            .environmentObject(stores.player)
            .environmentObject(stores.router)
            .environmentObject(stores.cloud)
            .environmentObject(stores.subscriptions)
    }
}
