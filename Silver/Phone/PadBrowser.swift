import SwiftUI

/// The iPad's pages beside a sidebar with the open videos.
struct PadBrowser: View {
    /// Zero while hidden.
    let sidebar: CGFloat
    let searchRequests: Int
    @EnvironmentObject private var router: Router
    /// Kept, so that each page is found again as it was.
    @State private var visited: [Router.Tab] = []

    var body: some View {
        HStack(spacing: 0) {
            if sidebar > 0 {
                PadSidebar(searchRequests: searchRequests)
                    .frame(width: sidebar - 1)
                Divider().ignoresSafeArea()
            }
            ZStack {
                ForEach(visited, id: \.self) { tab in
                    PageStack(tab: tab) { root(of: tab).toolbar { AccountButton() } }
                        .opacity(tab == router.tab ? 1 : 0)
                        .allowsHitTesting(tab == router.tab)
                        .accessibilityHidden(tab != router.tab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { visit(router.tab) }
        .onChange(of: router.tab, perform: visit)
    }

    private func visit(_ tab: Router.Tab) {
        if !visited.contains(tab) { visited.append(tab) }
    }

    @ViewBuilder
    private func root(of tab: Router.Tab) -> some View {
        switch tab {
        case .home: FeedView(source: .home).navigationTitle("Home")
        case .subscriptions: SubscriptionsView()
        case .library: LibraryView()
        case .search: FeedView(source: .search(router.query)).id(router.query).navigationTitle(router.query)
        }
    }
}

private struct PadSidebar: View {
    let searchRequests: Int
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @AppStorage("showsSidebar") private var showsSidebar = true
    @State private var text = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Silver").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { showsSidebar = false } label: {
                    Image(systemName: "sidebar.left").font(.body).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Hide sidebar")
            }
            .padding(.leading, 18).padding(.trailing, 6)
            searchField.padding(.horizontal, 10).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 2) {
                    page(.home, "Home", "house")
                    page(.subscriptions, "Subscriptions", "play.square.stack")
                    page(.library, "Library", "rectangle.stack")
                    if !router.query.isEmpty { page(.search, router.query, "magnifyingglass") }
                    if !player.list.tabs.isEmpty {
                        Text("Open videos").font(.caption.weight(.semibold)).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(player.list.tabs, content: video)
                    }
                }
                .padding(.horizontal, 10)
            }
            ContinueBanner().padding(.vertical, 10)
        }
        .background(Color(.secondarySystemBackground))
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundColor(.secondary).accessibilityHidden(true)
            TextField("Search or paste a link", text: $text)
                .submitLabel(.search)
                .disableAutocorrection(true)
                .focused($isSearching)
                .onSubmit {
                    router.search(text)
                    text = router.query // Empties it if this was a link.
                }
                .onChange(of: searchRequests) { _ in isSearching = true }
                .accessibilityIdentifier("search")
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 8).frame(height: 36)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
        .onAppear { text = router.query }
    }

    private func page(_ tab: Router.Tab, _ title: String, _ image: String) -> some View {
        let isCurrent = !player.isExpanded && router.tab == tab
        return Button {
            player.isExpanded = false
            router.select(tab)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: image).foregroundColor(.accentColor).frame(width: 26)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 44)
            .background(isCurrent ? Color(.systemFill) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("page")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private func video(_ tab: VideoTab) -> some View {
        let isCurrent = tab.id == player.list.currentID
        return HStack(spacing: 0) {
            Button { player.select(tab.id) } label: {
                HStack(spacing: 8) {
                    VideoThumbnail(video: tab.video, progress: tab.duration > 0 ? tab.time / tab.duration : nil,
                                   showsBadges: false)
                        .frame(width: 72, height: 40.5)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                    VideoTitle(video: tab.video)
                        .font(.caption.weight(isCurrent ? .semibold : .regular))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("open-video")
            .accessibilityAddTraits(isCurrent && player.isExpanded ? .isSelected : [])
            Button { player.close(tab.id) } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                    .frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Close \(tab.video.title)")
        }
        .buttonStyle(.plain)
        .padding(.leading, 8).padding(.vertical, 5)
        .background(isCurrent && player.isExpanded ? Color(.systemFill) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .contextMenu {
            Button { player.close(tab.id) } label: { Label("Close", systemImage: "xmark") }
            Button { player.closeOthers(tab.id) } label: { Label("Close others", systemImage: "xmark.square") }
            Button { UIPasteboard.general.string = "https://youtu.be/\(tab.video.id)" } label: {
                Label("Copy link", systemImage: "link")
            }
        }
    }
}

/// The Mac's shortcuts, for an iPad with a keyboard.
struct PadKeys: View {
    @Binding var fillsScreen: Bool
    let search: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    /// Keys without ⌘ belong to a text field while one is in use.
    @State private var isTyping = false

    var body: some View {
        Group {
            Button("Search", action: search).keyboardShortcut("f")
            Button("New Search", action: search).keyboardShortcut("t")
            Button("Reload") { router.reload() }.keyboardShortcut("r")
            Button("Back") { if player.isExpanded { player.isExpanded = false } else { router.goBack() } }
                .keyboardShortcut("[")
            Button("Close Video") { player.list.currentID.map(player.close) }.keyboardShortcut("w")
            Button("Reopen Closed Video") { player.reopenClosed() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Next Video") { player.selectTab(offset: 1) }.keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Video") { player.selectTab(offset: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            if !isTyping, router.sheet == nil, player.video != nil { playback }
        }
        .frame(width: 1, height: 1)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in
            isTyping = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { _ in
            isTyping = false
        }
    }

    @ViewBuilder
    private var playback: some View {
        Group {
            Button("Play or Pause") { player.togglePlay() }.keyboardShortcut(.space, modifiers: [])
            Button("Full Screen") {
                player.isExpanded = true
                fillsScreen.toggle()
            }
            .keyboardShortcut("f", modifiers: [])
            Button("Back 5 Seconds") { player.seek(to: player.playback.state.time - 5) }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("Forward 5 Seconds") { player.seek(to: player.playback.state.time + 5) }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("Leave") { if fillsScreen { fillsScreen = false } else { player.isExpanded = false } }
                .keyboardShortcut(.escape, modifiers: [])
        }
        Group {
            key("k", "Play or Pause")
            key("j", "Skip Back")
            key("l", "Skip Forward")
            key("m", "Mute")
            key("c", "Captions")
            Button("Slower") { _ = player.press("<") }.keyboardShortcut(",", modifiers: .shift)
            Button("Faster") { _ = player.press(">") }.keyboardShortcut(".", modifiers: .shift)
        }
        ForEach(0..<10, id: \.self) { key("\($0)", "Go to \($0 * 10)%") }
    }

    private func key(_ key: String, _ title: String) -> some View {
        Button(title) { _ = player.press(key) }.keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [])
    }
}
