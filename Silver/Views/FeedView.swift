import SwiftUI

@MainActor
final class FeedModel: ObservableObject {
    @Published private(set) var videos: [Video] = []
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false
    @Published private(set) var continuation: String?

    private var loadedKey: String?

    /// Loads unless `key` was already loaded, so switching tabs costs nothing.
    func load(_ source: FeedSource, from page: YouTubePage, key: String? = nil) async {
        if let key = key {
            if key == loadedKey { return }
            videos = []
        }
        error = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await page.feed(source)
            if Task.isCancelled { return }
            videos = result.videos
            continuation = result.continuation
            if key != nil { loadedKey = key }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func loadMore(_ source: FeedSource, from page: YouTubePage) async {
        guard let token = continuation else { return }
        continuation = nil
        guard let result = try? await page.feed(source, continuation: token) else {
            continuation = token
            return
        }
        let known = Set(videos.map(\.id))
        videos += result.videos.filter { !known.contains($0.id) }
        continuation = result.continuation
    }
}

struct FeedView: View {
    let source: FeedSource
    @StateObject private var model = FeedModel()
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        List {
            ForEach(model.videos) { video in
                VideoRow(video: video)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }
            if model.continuation != nil, !model.videos.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                    .id(model.videos.count)
                    .task { await model.loadMore(source, from: page) }
            }
            if player.video != nil {
                Color.clear.frame(height: MiniPlayer.height).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .overlay { placeholder }
        .refreshable { await model.load(source, from: page) }
        .task(id: "\(source)-\(page.session)") {
            await model.load(source, from: page, key: "\(source)-\(page.session)")
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if model.videos.isEmpty {
            if model.isLoading {
                ProgressView()
            } else if let error = model.error {
                VStack(spacing: 12) {
                    Text(error).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Button("Try again") { Task { await model.load(source, from: page) } }
                }
                .padding()
            } else if needsAccount {
                VStack(spacing: 12) {
                    Text("Sign in to see this").foregroundColor(.secondary)
                    Button("Sign in") { router.sheet = .web(YouTubePage.home) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Text("No videos").foregroundColor(.secondary)
            }
        }
    }

    private var needsAccount: Bool {
        !page.isSignedIn && [.home, .subscriptions, .history].contains(source)
    }
}

struct SearchView: View {
    @State private var text = ""
    @State private var query = ""

    var body: some View {
        NavigationView {
            Group {
                if query.isEmpty {
                    Text("Search YouTube").foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    FeedView(source: .search(query))
                }
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
            .onSubmit(of: .search) { query = text }
        }
        .navigationViewStyle(.stack)
    }
}
