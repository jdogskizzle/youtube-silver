import SwiftUI

struct RootView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            TabView(selection: Binding(get: { router.tab }, set: router.select)) {
                PageStack(tab: .home) {
                    FeedView(source: .home).navigationTitle("Home").toolbar { AccountButton() }
                }
                .tabItem { Label("Home", systemImage: "house") }.tag(Router.Tab.home)
                PageStack(tab: .subscriptions) { SubscriptionsView().toolbar { AccountButton() } }
                    .tabItem { Label("Subscriptions", systemImage: "play.square.stack") }
                    .tag(Router.Tab.subscriptions)
                PageStack(tab: .search) { SearchView() }
                    .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(Router.Tab.search)
                PageStack(tab: .library) { LibraryView().toolbar { AccountButton() } }
                    .tabItem { Label("Library", systemImage: "rectangle.stack") }.tag(Router.Tab.library)
            }
            // Always present, because the page needs to be on screen to run.
            PlayerPanel()
                .zIndex(player.video == nil ? -1 : 1)
        }
        .overlay(alignment: .bottom) { toast }
        .sheet(item: $router.sheet, content: sheet)
        .environment(\.openURL, OpenURLAction { url in
            router.follow(LinkTarget(url))
            return .handled
        })
        .task(id: "\(page.isSignedIn)-\(page.session)") { await page.refreshAccounts() }
        .onChange(of: scenePhase) { if $0 != .active { player.saveProgress() } }
    }

    @ViewBuilder
    private func sheet(_ sheet: Router.Sheet) -> some View {
        switch sheet {
        case .web(let url, let isSignIn): WebSheet(url: url, isSignIn: isSignIn)
        case .save(let video): SaveView(video: video)
        case .account: AccountView()
        case .tabs: TabsView()
        case .diagnostics: DiagnosticsView()
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let message = page.toast {
            Text(message)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 130)
                .allowsHitTesting(false)
        }
    }
}

private struct AccountButton: View {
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

// MARK: Pages within a tab

private struct PageStack<Content: View>: View {
    let tab: Router.Tab
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationView {
            content()
                .navigationBarTitleDisplayMode(.inline)
                .modifier(OpensPages(tab: tab, depth: 0))
        }
        .navigationViewStyle(.stack)
    }
}

/// Shows the page after this one when the router has one. iOS 15 has no way to
/// hand a navigation view its whole path, so each page opens the next.
private struct OpensPages: ViewModifier {
    let tab: Router.Tab
    let depth: Int
    @EnvironmentObject private var router: Router
    /// Kept so the page still has content while it slides away.
    @State private var last: Route?

    func body(content: Content) -> some View {
        let path = router.paths[tab] ?? []
        let route = path.count > depth ? path[depth] : nil
        content
            .background {
                NavigationLink(isActive: Binding(
                    get: { route != nil },
                    set: { if !$0 { router.close(tab, to: depth) } })
                ) {
                    if let shown = route ?? last {
                        RoutePage(route: shown).id(shown)
                            .navigationBarTitleDisplayMode(.inline)
                            .modifier(OpensPages(tab: tab, depth: depth + 1))
                    }
                } label: { EmptyView() }
                .isDetailLink(false)
                .hidden()
            }
            .onChange(of: route) { if let route = $0 { last = route } }
    }
}

private struct RoutePage: View {
    let route: Route

    var body: some View {
        switch route {
        case .channel(let channel): ChannelView(channel: channel)
        case .playlist(let playlist): PlaylistView(playlist: playlist)
        case .history: FeedView(source: .history).navigationTitle("History")
        case .channels: ChannelsView()
        case .search(let query): FeedView(source: .search(query)).navigationTitle(query)
        }
    }
}
