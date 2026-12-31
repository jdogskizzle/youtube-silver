import SwiftUI

@MainActor
final class FeedModel: ObservableObject {
    @Published private(set) var items: [FeedItem] = []
    @Published private(set) var error: String?
    @Published private(set) var isLoading = false
    @Published private(set) var continuation: String?

    private var loadedKey: String?

    /// Loads unless `key` was already loaded, so switching tabs costs nothing.
    func load(
        _ source: FeedSource, from page: YouTubePage, key: String? = nil,
        onLoad: (FeedPage) -> Void
    ) async {
        if let key = key {
            if key == loadedKey { return }
            items = []
            continuation = nil
        }
        error = nil
        isLoading = true
        defer { if !Task.isCancelled { isLoading = false } } // Otherwise another load took over.
        do {
            let result = try await page.feed(source)
            if Task.isCancelled { return }
            items = result.items
            continuation = result.continuation
            onLoad(result)
            if key != nil { loadedKey = key }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func loadMore(_ source: FeedSource, from page: YouTubePage) async {
        guard let token = continuation else { return }
        continuation = nil
        guard let result = try? await page.feed(source, continuation: token) else {
            if !Task.isCancelled { continuation = token }
            return
        }
        if Task.isCancelled { return } // The list has changed since.
        let known = Set(items.map(\.id))
        items += result.items.filter { !known.contains($0.id) }
        continuation = result.continuation
    }
}

/// A scrolling page of videos, with anything else that YouTube lists among
/// them. The header, if any, scrolls along at the top.
struct FeedView<Header: View>: View {
    let source: FeedSource
    var onLoad: (FeedPage) -> Void = { _ in }
    @ViewBuilder let header: () -> Header
    @StateObject private var model = FeedModel()
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        List {
            Group {
                if hasHeader {
                    header()
                    placeholder.frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(model.items, content: row)
                if model.continuation != nil, !model.items.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .id(model.items.count)
                        .task { await model.loadMore(source, from: page) }
                }
                if player.video != nil { Color.clear.frame(height: MiniPlayer.height) }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .overlay { if !hasHeader { placeholder } }
        .refreshable { await model.load(source, from: page, onLoad: onLoad) }
        .task(id: "\(source)-\(page.session)") {
            await model.load(source, from: page, key: "\(source)-\(page.session)", onLoad: onLoad)
        }
    }

    private var hasHeader: Bool { Header.self != EmptyView.self }

    @ViewBuilder
    private func row(_ item: FeedItem) -> some View {
        switch item.kind {
        case .video(let video): VideoRow(video: video)
        case .playlist(let playlist): PlaylistRow(playlist: playlist)
        case .channel(let channel): ChannelRow(summary: channel)
        case .heading(let title, let playlist):
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let playlist = playlist {
                    Button("See all") { router.open(.playlist(playlist)) }
                        .font(.subheadline).buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if model.items.isEmpty {
            if model.isLoading {
                ProgressView()
            } else if let error = model.error {
                VStack(spacing: 12) {
                    Text(error).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Button("Try again") { Task { await model.load(source, from: page, onLoad: onLoad) } }
                        .buttonStyle(.borderless)
                }
                .padding()
            } else if source.needsAccount && !page.isSignedIn {
                SignInPrompt()
            } else {
                Text("No videos").foregroundColor(.secondary)
            }
        }
    }
}

extension FeedView where Header == EmptyView {
    init(source: FeedSource) { self.init(source: source) { EmptyView() } }
}

struct SignInPrompt: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        VStack(spacing: 12) {
            Text("Sign in to see this").foregroundColor(.secondary)
            Button("Sign in") { router.sheet = .signIn }.buttonStyle(.borderedProminent)
        }
    }
}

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
        .navigationTitle("Search")
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .onSubmit(of: .search) { query = text }
    }
}
