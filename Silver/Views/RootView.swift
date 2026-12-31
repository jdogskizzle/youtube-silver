import SwiftUI

/// Decides which sheet is on screen.
@MainActor
final class Router: ObservableObject {
    enum Sheet: Identifiable {
        case channel(Channel)
        case web(URL)
        case diagnostics

        var id: String {
            switch self {
            case .channel(let channel): return channel.id
            case .web(let url): return url.absoluteString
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
        .onChange(of: player.video?.id) { id in
            if id != nil, case .channel = router.sheet { router.sheet = nil }
        }
    }

    private func tab(_ source: FeedSource, _ title: String, _ icon: String) -> some View {
        NavigationView {
            FeedView(source: source)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { AccountMenu() }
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
        case .web(let url):
            WebSheet(url: url)
                .onDisappear { Task { await page.accountMayHaveChanged() } }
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

private struct AccountMenu: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router

    var body: some View {
        Menu {
            Button(page.isSignedIn ? "Open YouTube" : "Sign in") {
                router.sheet = .web(YouTubePage.home)
            }
            Button("Diagnostics") { router.sheet = .diagnostics }
        } label: {
            Image(systemName: page.isSignedIn ? "person.crop.circle.fill" : "person.crop.circle")
        }
        .accessibilityLabel("Account")
    }
}
