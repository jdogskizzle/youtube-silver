import SwiftUI
import WebKit

struct ContentView: View {
    @StateObject private var tab = WebTab()
    @State private var showingDiagnostics = false

    var body: some View {
        VStack(spacing: 0) {
            WebView(webView: tab.webView)
                .overlay(alignment: .bottom) { toast }
            Divider()
            toolbar
        }
        .sheet(isPresented: $showingDiagnostics) {
            DiagnosticsView(tab: tab)
        }
    }

    private var toolbar: some View {
        HStack {
            button("chevron.left", "Back") { tab.webView.goBack() }
                .disabled(!tab.canGoBack)
            button("chevron.right", "Forward") { tab.webView.goForward() }
                .disabled(!tab.canGoForward)
            button("house", "Home") { tab.loadHome() }
            button("arrow.clockwise", "Reload") { tab.webView.reload() }
            button("stethoscope", "Diagnostics") { showingDiagnostics = true }
        }
        .padding(.vertical, 10)
    }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(maxWidth: .infinity)
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var toast: some View {
        if let message = tab.toast {
            Text(message)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .padding(.bottom, 12)
                .allowsHitTesting(false)
        }
    }
}

struct WebView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
