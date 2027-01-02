import SwiftUI

struct SearchView: View {
    @State private var text = ""
    @EnvironmentObject private var router: Router

    var body: some View {
        Group {
            if router.query.isEmpty {
                Text("Search YouTube").foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                FeedView(source: .search(router.query))
            }
        }
        .pageTitle("Search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .onSubmit(of: .search) { router.search(text) }
        .onAppear { if text.isEmpty { text = router.query } }
    }
}
