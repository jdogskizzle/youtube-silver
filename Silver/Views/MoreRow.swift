import SwiftUI

/// Ends a list that goes on. Loads the next part once scrolled into view. Must
/// stay in the list until that is done, because removing it stops the loading.
struct MoreRow: View {
    let load: () async throws -> Void
    @State private var hasFailed = false

    var body: some View {
        Group {
            if hasFailed {
                Button("Try again") { hasFailed = false }.buttonStyle(.borderless)
            } else {
                ProgressView().task {
                    do { try await load() } catch { if !Task.isCancelled { hasFailed = true } }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }
}
