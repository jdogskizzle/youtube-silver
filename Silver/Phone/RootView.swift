import SwiftUI

struct RootView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height

    /// Kept up to date below. Starts with the likeliest, so that nothing loads twice.
    @State private var size = UIScreen.main.bounds.size
    @State private var fillsScreen = false
    @State private var searchRequests = 0
    @AppStorage("showsSidebar") private var showsSidebar = true
    #if DEBUG
    /// Stands in for sharing the screen with another app, which tests cannot do.
    @State private var isSqueezed = false
    #endif

    /// Sharing the screen can leave an iPad app as narrow as an iPhone.
    private var isWide: Bool { Platform.isPad && size.width >= 700 }
    private var sidebar: CGFloat { !showsSidebar ? 0 : size.width > size.height ? 270 : 230 }

    var body: some View {
        content
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { size = geometry.size }
                        .onChange(of: geometry.size) { size = $0 }
                }
                .ignoresSafeArea(.keyboard)
            }
            #if DEBUG
            .frame(maxWidth: isSqueezed ? 400 : .infinity)
            .overlay(alignment: .topTrailing) {
                if ProcessInfo.processInfo.arguments.contains("-squeezes") { Button("Squeeze") { isSqueezed.toggle() } }
            }
            #endif
            .sheet(item: $router.sheet, content: SheetContent.init)
            .environment(\.openURL, OpenURLAction { url in
                router.follow(LinkTarget(url))
                return .handled
            })
            .task(id: "\(page.isSignedIn)-\(page.session)") { await page.refreshAccounts() }
            .onChange(of: scenePhase) { if $0 != .active { player.saveProgress() } }
    }

    private var content: some View {
        ZStack {
            if isWide {
                PadBrowser(sidebar: sidebar, searchRequests: searchRequests).environment(\.isWide, true)
            } else {
                tabs
            }
            // Always present, because the page needs to be on screen to run.
            PlayerPanel(sidebar: isWide ? sidebar : nil, fillsScreen: $fillsScreen) { showsSidebar = true }
                .environment(\.isWide, isWide)
                .zIndex(player.video == nil ? -1 : 1)
            if Platform.isPad { PadKeys(fillsScreen: $fillsScreen, search: focusSearch) }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                Toast()
                if isWide ? sidebar == 0 && !player.isExpanded : height != .compact { ContinueBanner().frame(maxWidth: 480) }
            }
            .padding(.bottom, isWide ? 24 : player.isExpanded ? 62 : player.video == nil ? 59 : 59 + MiniPlayer.height)
        }
    }

    private var tabs: some View {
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
    }

    private func focusSearch() {
        fillsScreen = false
        if isWide {
            showsSidebar = true
            // The field may only just be coming into view.
            DispatchQueue.main.async { searchRequests += 1 }
        } else {
            player.isExpanded = false
            if router.tab != .search { router.select(.search) }
        }
    }
}

// MARK: Pages within a tab

struct PageStack<Content: View>: View {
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
            .modifier(OffersSidebar())
    }
}

/// Puts the sidebar's button on every page while the sidebar is hidden.
private struct OffersSidebar: ViewModifier {
    @Environment(\.isWide) private var isWide
    @AppStorage("showsSidebar") private var showsSidebar = true

    func body(content: Content) -> some View {
        if isWide {
            content.toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !showsSidebar {
                        Button { showsSidebar = true } label: { Image(systemName: "sidebar.left") }
                            .accessibilityLabel("Show sidebar")
                    }
                }
            }
        } else {
            content
        }
    }
}
