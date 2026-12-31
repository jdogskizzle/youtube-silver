import SwiftUI
import WebKit

/// YouTube's and Google's own sites, for signing in and anything not yet native.
struct WebSheet: View {
    let url: URL
    let isSignIn: Bool
    @EnvironmentObject private var page: YouTubePage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Site(url: url, onSignIn: isSignIn ? { dismiss() } : nil)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(isSignIn ? "Sign in" : "YouTube")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
        .navigationViewStyle(.stack)
        .task { await page.willShowSite() }
        .onDisappear { Task { await page.didShowSite() } }
    }

    private struct Site: UIViewRepresentable {
        let url: URL
        let onSignIn: (() -> Void)?

        func makeCoordinator() -> Coordinator { Coordinator(onSignIn: onSignIn) }

        func makeUIView(context: Context) -> WKWebView {
            let config = YouTubePage.configuration()
            config.userContentController.addUserScript(YouTubePage.script("adblock", world: .page))
            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = context.coordinator
            webView.uiDelegate = context.coordinator
            webView.allowsBackForwardNavigationGestures = true
            webView.load(URLRequest(url: url))
            return webView
        }

        func updateUIView(_ uiView: WKWebView, context: Context) {}
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let onSignIn: (() -> Void)?
        private var visitedGoogle = false

        init(onSignIn: (() -> Void)?) { self.onSignIn = onSignIn }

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
