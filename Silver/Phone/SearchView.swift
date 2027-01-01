import SwiftUI

struct SearchView: View {
    @State private var text = ""
    @State private var query = ""
    @EnvironmentObject private var router: Router

    var body: some View {
        Group {
            if query.isEmpty {
                Text("Search YouTube").foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FeedView(source: .search(query))
            }
        }
        .pageTitle("Search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .onSubmit(of: .search) { if !router.openLink(text.trimmingCharacters(in: .whitespacesAndNewlines)) { query = text } }
    }
}
