import SwiftUI

struct MacRootView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var window: WindowState
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar().navigationSplitViewColumnWidth(min: 200, ideal: 250, max: 360)
        } detail: {
            ZStack {
                BrowseArea().zIndex(0)
                // Always present, because the page needs to be in a window to run.
                PlayerArea().zIndex(player.video == nil ? -1 : 1)
            }
            .overlay(alignment: .bottom) { Toast().padding(.bottom, 30) }
            .navigationTitle(title)
            .toolbar { toolbar }
            .toolbar(fillsScreen && window.isFullScreen ? .hidden : .automatic, for: .windowToolbar)
        }
        .sheet(item: $router.sheet, content: SheetContent.init)
        .environment(\.openURL, OpenURLAction { url in
            router.follow(LinkTarget(url))
            return .handled
        })
        .onChange(of: player.isExpanded && player.video != nil) { if !$0 { window.uncover() } }
        .onChange(of: router.sheet == nil) { if !$0 { window.uncover() } }
        .onChange(of: fillsScreen) { columns = $0 ? .detailOnly : .all }
        .task(id: "\(page.isSignedIn)-\(page.session)") { await page.refreshAccounts() }
    }

    private var fillsScreen: Bool { window.fillsScreen && player.isExpanded && player.video != nil }

    private var title: String {
        if player.isExpanded, let video = player.video { return video.title }
        switch router.paths[router.tab]?.last {
        case .channel(let channel): return channel.name.isEmpty ? "Channel" : channel.name
        case .playlist(let playlist): return playlist.title.isEmpty ? "Playlist" : playlist.title
        case .history: return "History"
        case .channels: return "Channels"
        case .search(let query): return query
        case nil:
            switch router.tab {
            case .home: return "Home"
            case .subscriptions: return "Subscriptions"
            case .library: return "Library"
            case .search: return router.query
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                if player.isExpanded { player.isExpanded = false } else { router.goBack() }
            } label: { Label("Back", systemImage: "chevron.left") }
                .keyboardShortcut("[")
                .disabled(!player.isExpanded && (router.paths[router.tab] ?? []).isEmpty)
        }
        ToolbarItem(placement: .principal) { SearchField() }
        ToolbarItem { AccountButton() }
    }
}

private struct SearchField: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var window: WindowState
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Search or paste a link", text: $text)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 200, idealWidth: 340, maxWidth: 420)
            .focused($isFocused)
            .onSubmit {
                router.search(text)
                text = router.query // Empties it if this was a link.
                // Gives the keys back to the video, once the field has finished.
                DispatchQueue.main.async {
                    isFocused = false
                    NSApp.mainWindow?.makeFirstResponder(nil)
                }
            }
            .onChange(of: window.searchRequests) { _ in isFocused = true }
            .accessibilityIdentifier("search")
    }
}

// MARK: Sidebar

private struct Sidebar: View {
    private enum Item: Hashable {
        case page(Router.Tab)
        case video(UUID)
    }

    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        List(selection: selection) {
            Section {
                Label("Home", systemImage: "house").tag(Item.page(.home))
                Label("Subscriptions", systemImage: "play.square.stack").tag(Item.page(.subscriptions))
                Label("Library", systemImage: "rectangle.stack").tag(Item.page(.library))
                if !router.query.isEmpty {
                    Label(router.query, systemImage: "magnifyingglass").lineLimit(1).tag(Item.page(.search))
                }
            }
            if !player.list.tabs.isEmpty {
                Section("Open videos") {
                    ForEach(player.list.tabs) { SidebarVideo(tab: $0).tag(Item.video($0.id)) }
                        .onMove(perform: player.moveTabs)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { ContinueBanner().padding(.bottom, 10) }
    }

    private var selection: Binding<Item?> {
        Binding {
            if player.isExpanded, let id = player.list.currentID { return .video(id) }
            return .page(router.tab)
        } set: { item in
            switch item {
            case .page(let tab):
                player.isExpanded = false
                router.select(tab)
            case .video(let id): player.select(id)
            case nil: break
            }
        }
    }
}

private struct SidebarVideo: View {
    let tab: VideoTab
    @EnvironmentObject private var player: Player
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            VideoThumbnail(video: tab.video, progress: tab.duration > 0 ? tab.time / tab.duration : nil,
                           showsBadges: false)
                .frame(width: 64, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VideoTitle(video: tab.video)
                .font(.caption.weight(tab.id == player.list.currentID ? .semibold : .regular))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { player.close(tab.id) } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                    .frame(width: 18, height: 18).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .accessibilityLabel("Close \(tab.video.title)")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .help(tab.video.title)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("open-video")
        .contextMenu {
            Button("Close") { player.close(tab.id) }
            Button("Close Others") { player.closeOthers(tab.id) }
            Divider()
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("https://youtu.be/\(tab.video.id)", forType: .string)
            }
        }
    }
}

// MARK: Browsing

/// Keeps every page that was opened, so going back finds it as it was.
private struct BrowseArea: View {
    @EnvironmentObject private var router: Router
    @State private var visited: [Router.Tab] = [.home]

    var body: some View {
        ZStack {
            ForEach(visited, id: \.self) { tab in
                pages(of: tab).modifier(Shown(tab == router.tab))
            }
        }
        .background(Color(.systemBackground))
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .onChange(of: router.tab) { if !visited.contains($0) { visited.append($0) } }
    }

    private func pages(of tab: Router.Tab) -> some View {
        let path = router.paths[tab] ?? []
        return ZStack {
            root(of: tab).modifier(Shown(path.isEmpty))
            ForEach(Array(path.enumerated()), id: \.offset) { index, route in
                RoutePage(route: route).id(route).modifier(Shown(index == path.count - 1))
            }
        }
    }

    @ViewBuilder
    private func root(of tab: Router.Tab) -> some View {
        switch tab {
        case .home: FeedView(source: .home)
        case .subscriptions: SubscriptionsView()
        case .library: LibraryView()
        case .search: FeedView(source: .search(router.query)).id(router.query)
        }
    }
}

private struct Shown: ViewModifier {
    let isShown: Bool
    init(_ isShown: Bool) { self.isShown = isShown }

    func body(content: Content) -> some View {
        content.opacity(isShown ? 1 : 0).allowsHitTesting(isShown).accessibilityHidden(!isShown)
    }
}
