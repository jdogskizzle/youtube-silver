import SwiftUI

/// Shows whether each prototype feature is actually doing something on the page.
struct DiagnosticsView: View {
    @ObservedObject var tab: WebTab
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    row("Signed in", tab.isSignedIn ? "Yes" : "No")
                    row("Watch-time reports seen", "\(tab.count(of: .history))")
                    row("Ad data removed", "\(tab.count(of: .adStripped))")
                    row("Ads skipped as fallback", "\(tab.count(of: .adFallback))")
                    row("Segments skipped", "\(tab.count(of: .segmentSkipped))")
                } footer: {
                    Text("A watch-time report only shows that the page sent one. Check your YouTube history on another device to confirm it was recorded.")
                }
                Section("Log") {
                    ForEach(tab.events.reversed()) { event in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.kind.rawValue + (event.detail.isEmpty ? "" : ": \(event.detail)"))
                            Text(event.date, style: .time)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .navigationViewStyle(.stack)
        .task { await tab.refreshSignInState() }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}
