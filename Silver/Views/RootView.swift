import SwiftUI

/// Decides which sheet is on screen.
@MainActor
final class Router: ObservableObject {
    enum Sheet: Identifiable {
        case channel(Channel)
        /// `isSignIn` closes the page by itself once signed in.
        case web(URL, isSignIn: Bool = false)
        case account
        case tabs
        case diagnostics

        var id: String {
            switch self {
            case .channel(let channel): return channel.id
            case .web(let url, _): return url.absoluteString
            case .account: return "account"
            case .tabs: return "tabs"
            case .diagnostics: return "diagnostics"
            }
        }
    }

    @Published var sheet: Sheet?
}

struct RootView: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            TabView {
                tab(.home, "Home", "house")
                tab(.subscriptions, "Subscriptions", "play.square.stack")
                SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }
                tab(.history, "History", "clock")
            }
            // Always present, because the page needs to be on screen to run.
            PlayerPanel()
                .zIndex(player.video == nil ? -1 : 1)
        }
        .overlay(alignment: .bottom) { toast }
        .sheet(item: $router.sheet, content: sheet)
        .task(id: "\(page.isSignedIn)-\(page.session)") { await page.refreshAccounts() }
        .onChange(of: scenePhase) { if $0 != .active { player.saveProgress() } }
        .onChange(of: player.video?.id) { id in
            if id != nil, case .channel = router.sheet { router.sheet = nil }
        }
    }

    private func tab(_ source: FeedSource, _ title: String, _ icon: String) -> some View {
        NavigationView {
            FeedView(source: source)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { AccountButton() }
        }
        .navigationViewStyle(.stack)
        .tabItem { Label(title, systemImage: icon) }
    }

    @ViewBuilder
    private func sheet(_ sheet: Router.Sheet) -> some View {
        switch sheet {
        case .channel(let channel):
            NavigationView {
                FeedView(source: .channel(channel.id))
                    .navigationTitle(channel.name)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { router.sheet = nil } }
            }
            .navigationViewStyle(.stack)
        case .web(let url, let isSignIn):
            WebSheet(url: url, isSignIn: isSignIn)
        case .account:
            AccountView()
        case .tabs:
            TabsView()
        case .diagnostics:
            DiagnosticsView()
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
