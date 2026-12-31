import SwiftUI

struct SearchView: View {
    @State private var text = ""
    @State private var query = ""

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
        .onSubmit(of: .search) { query = text }
    }
}
