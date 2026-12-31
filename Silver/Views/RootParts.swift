import SwiftUI

// Pieces that the iPhone's and the Mac's main screens have in common.

struct SheetContent: View {
    let sheet: Router.Sheet

    var body: some View {
        switch sheet {
        case .web(let url, let isSignIn): WebSheet(url: url, isSignIn: isSignIn)
        case .save(let video): SaveView(video: video)
        case .account: AccountView()
        case .diagnostics: DiagnosticsView()
        case .tabs:
            #if os(iOS)
            TabsView()
            #else
            EmptyView() // The sidebar lists them.
            #endif
        }
    }
}

struct Toast: View {
    @EnvironmentObject private var page: YouTubePage

    var body: some View {
        if let message = page.toast {
            Text(message)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .allowsHitTesting(false)
        }
    }
}

struct AccountButton: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { router.sheet = .account } label: {
            if let avatar = page.accounts.first(where: \.isSelected)?.avatar {
                Avatar(url: avatar, size: 28)
            } else {
                Image(systemName: page.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
            }
        }
        .accessibilityLabel("Account and settings")
    }
}

struct RoutePage: View {
    let route: Route

    var body: some View {
        switch route {
        case .channel(let channel): ChannelView(channel: channel)
        case .playlist(let playlist): PlaylistView(playlist: playlist)
        case .history: FeedView(source: .history).pageTitle("History")
        case .channels: ChannelsView()
        case .search(let query): FeedView(source: .search(query)).pageTitle(query)
        }
    }
}
