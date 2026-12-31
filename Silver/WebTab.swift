import Combine
import UIKit
import WebKit

struct TabEvent: Identifiable {
    enum Kind: String {
        case adStripped = "ad-stripped"
        case adFallback = "ad-fallback"
        case history
        case segmentsLoaded = "segments-loaded"
        case segmentSkipped = "segment-skipped"
        case error
    }

    let id = UUID()
    let date = Date()
    let kind: Kind
    let detail: String
}

/// One YouTube page and everything attached to it.
@MainActor
final class WebTab: NSObject, ObservableObject {
    static let home = URL(string: "https://m.youtube.com/")!
    private static let maxEvents = 200

    let webView: WKWebView

    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isSignedIn = false
    @Published private(set) var events: [TabEvent] = []
    @Published private(set) var toast: String?
    @Published private var counts: [TabEvent.Kind: Int] = [:]

    private var toastTask: Task<Void, Never>?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Keeps the login between launches.
        config.allowsInlineMediaPlayback = true
        if #available(iOS 15.4, *) {
            config.preferences.isElementFullscreenEnabled = true
        }
        // A bare web view omits the Version and Safari tokens, and YouTube
        // serves unrecognised browsers a reduced page.
        let version = UIDevice.current.systemVersion
            .split(separator: ".").prefix(2).joined(separator: ".")
        config.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        let scripts = config.userContentController
        // Must share the page's JavaScript world to intercept its data.
        Self.addScript("adblock", to: scripts, world: .page)
        // Isolated, so the page cannot see it or call the native bridge.
        Self.addScript("sponsorblock", to: scripts, world: .defaultClient)
        scripts.addScriptMessageHandler(
            ScriptBridge(tab: self), contentWorld: .defaultClient, name: "silver")

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif

        webView.publisher(for: \.canGoBack).assign(to: &$canGoBack)
        webView.publisher(for: \.canGoForward).assign(to: &$canGoForward)
        loadHome()
    }

    func loadHome() {
        webView.load(URLRequest(url: Self.home))
    }

    func count(of kind: TabEvent.Kind) -> Int { counts[kind, default: 0] }

    func record(_ kind: TabEvent.Kind, detail: String = "") {
        counts[kind, default: 0] += 1
        events.append(TabEvent(kind: kind, detail: detail))
        if events.count > Self.maxEvents { events.removeFirst() }
        if kind == .segmentSkipped { show("Skipped \(detail)") }
    }

    func refreshSignInState() async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        isSignedIn = cookies.contains {
            $0.name == "LOGIN_INFO" && $0.domain.hasSuffix("youtube.com")
        }
    }

    private func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    private static func addScript(
        _ name: String, to controller: WKUserContentController, world: WKContentWorld
    ) {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { fatalError("Missing bundled script \(name).js") }
        controller.addUserScript(WKUserScript(
            source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world))
    }
}

extension WebTab: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        // Blocks youtube:// and similar links that jump to the official app.
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        return ["http", "https", "about", "blob", "data"].contains(scheme) ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { await refreshSignInState() }
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if (error as NSError).code != NSURLErrorCancelled {
            record(.error, detail: error.localizedDescription)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        record(.error, detail: "Web process ended; reloading")
        webView.reload()
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // No tabs yet, so links that ask for a new window open in this one.
        webView.load(navigationAction.request)
        return nil
    }
}
