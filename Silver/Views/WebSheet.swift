import SwiftUI
import WebKit

/// YouTube's own site, for signing in and anything not yet native.
struct WebSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Site(url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("YouTube")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
        .navigationViewStyle(.stack)
    }

    private struct Site: UIViewRepresentable {
        let url: URL

        func makeCoordinator() -> Coordinator { Coordinator() }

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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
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
