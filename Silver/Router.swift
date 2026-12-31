import UIKit

enum Route: Hashable {
    case channel(Channel)
    case playlist(Playlist)
    case history
    case channels
    case search(String)
}

/// Decides what is on screen: the selected tab, the pages opened within each,
/// and any sheet.
@MainActor
final class Router: ObservableObject {
    enum Tab: Hashable { case home, subscriptions, search, library }

    enum Sheet: Identifiable {
        /// `isSignIn` closes the page by itself once signed in.
        case web(URL, isSignIn: Bool = false)
        case save(Video)
        case account
        case tabs
        case diagnostics

        var id: String {
            switch self {
            case .web(let url, _): return url.absoluteString
            case .save(let video): return "save-" + video.id
            case .account: return "account"
            case .tabs: return "tabs"
            case .diagnostics: return "diagnostics"
            }
        }
    }

    @Published var sheet: Sheet?
    @Published private(set) var tab = Tab.home
    @Published private(set) var paths: [Tab: [Route]] = [:]

    private let page: YouTubePage
    private let player: Player

    init(page: YouTubePage, player: Player) {
        self.page = page
        self.player = player
    }

    /// Choosing the tab already on screen goes back to its first page.
    func select(_ new: Tab) {
        if new == tab { paths[new] = [] }
        tab = new
    }

    /// Opens a page in the current tab, moving the player out of the way.
    func open(_ route: Route) {
        player.isExpanded = false
        sheet = nil
        if paths[tab]?.last != route { paths[tab, default: []].append(route) }
    }

    func close(_ tab: Tab, to depth: Int) {
        if let path = paths[tab], path.count > depth { paths[tab] = Array(path.prefix(depth)) }
    }

    /// Runs the action, or offers to sign in if it needs an account.
    func withAccount(_ action: () -> Void) {
        if page.isSignedIn { action() } else { sheet = .signIn }
    }

    func follow(_ target: LinkTarget) {
        switch target {
        case .video(let id, let time): player.play(Video(id: id, title: ""), at: time)
        case .playlist(let id): open(.playlist(Playlist(id: id, title: "")))
        case .channel(let id): open(.channel(Channel(id: id, name: "")))
        case .search(let query): open(.search(query))
        case .lookUp(let url):
            Task {
                let found = (try? await page.resolve(url)) ?? .web(url)
                if case .lookUp = found { follow(.web(url)) } else { follow(found) }
            }
        case .web(let url):
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
            // YouTube's other pages open here, as iOS would launch its app.
            if url.host?.hasSuffix("youtube.com") == true { sheet = .web(url) }
            else { UIApplication.shared.open(url) }
        }
    }
}
