import SwiftUI

/// Shows whether each prototype feature is actually doing something on the page.
struct DiagnosticsView: View {
    @EnvironmentObject private var page: YouTubePage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    row("Signed in", page.isSignedIn ? "Yes" : "No")
                    row("Watch-time reports seen", "\(count(.history))")
                    row("Ad data removed", "\(count(.adStripped))")
                    row("Ads skipped as fallback", "\(count(.adFallback))")
                    row("Segments skipped", "\(count(.segmentSkipped))")
                } footer: {
                    Text("A watch-time report only shows that the page sent one. Check your YouTube history on another device to confirm it was recorded.")
                }
                Section {
                    Toggle("Block ads", isOn: $page.blocksAds)
                } footer: {
                    Text("Compare the \u{201C}started\u{201D} times below with this on and off to see whether ad blocking slows videos down.")
                }
                Section("Log") {
                    ForEach(page.events.reversed()) { event in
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
    }

    private func count(_ kind: PageEvent.Kind) -> Int { page.counts[kind, default: 0] }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundColor(.secondary)
        }
    }
}
