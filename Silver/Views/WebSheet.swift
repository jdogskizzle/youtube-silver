import SwiftUI
import WebKit

/// YouTube's and Google's own sites, for signing in and anything not yet native.
struct WebSheet: View {
    let url: URL
    let isSignIn: Bool
    @EnvironmentObject private var page: YouTubePage
    @Environment(\.dismiss) private var dismiss
    /// Kept here because a web view does not keep its delegates alive.
    @StateObject private var delegate = Coordinator()

    var body: some View {
        SheetStack {
            WebViewHost(make: makeSite)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(isSignIn ? "Sign in" : "YouTube")
                .inlineTitle()
                .toolbar { ToolbarItem(placement: .done) { Button("Done") { dismiss() } } }
        }
        .task { await page.willShowSite() }
        .onDisappear { Task { await page.didShowSite() } }
    }

    private func makeSite() -> WKWebView {
        let config = YouTubePage.configuration()
        config.userContentController.addUserScript(YouTubePage.script("adblock", world: .page))
        let webView = WKWebView(frame: .zero, configuration: config)
        if isSignIn { delegate.onSignIn = { dismiss() } }
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    @MainActor
    final class Coordinator: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
        var onSignIn: (() -> Void)?
        private var visitedGoogle = false

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let onSignIn = onSignIn, let host = webView.url?.host else { return }
            if host == "accounts.google.com" { visitedGoogle = true }
            guard visitedGoogle, host.hasSuffix("youtube.com") else { return }
            Task { if await YouTubePage.loginCookie() != nil { onSignIn() } }
        }

        func webView(
            _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            navigationAction.request.url.map(isWebLink) == true ? .allow : .cancel
        }

        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            webView.load(navigationAction.request)
            return nil
        }
    }
}
