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

    func loadMore(_ source: FeedSource, from page: YouTubePage) async throws {
        guard let token = continuation else { return }
        let more = try await Paging.more(after: token, known: items) {
            let result = try await page.feed(source, continuation: $0)
            return (result.items, result.continuation)
        }
        guard continuation == token else { return } // The list has changed since.
        items += more.items
        continuation = more.continuation
    }
}

/// A scrolling page of videos, with anything else that YouTube lists among
/// them. The header, if any, scrolls along at the top.
struct FeedView<Header: View>: View {
    let source: FeedSource
    /// Lists the videos one per line with their places, on the Mac.
    var isNumbered = false
    var onLoad: (FeedPage) -> Void = { _ in }
    @ViewBuilder let header: () -> Header
    @StateObject private var model = FeedModel()
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        content
            .overlay { if !hasHeader { placeholder } }
            .refreshable { await reload() }
            .task(id: "\(source)-\(page.session)-\(router.reloads)") {
                let key = "\(source)-\(page.session)-\(router.reloads)"
                await model.load(source, from: page, key: key, onLoad: onLoad)
            }
    }

    private func reload() async { await model.load(source, from: page, onLoad: onLoad) }

    #if os(macOS)
    /// Fits as many columns as the window has room for. The list's rows are made
    /// here because a lazy grid within a lazy stack can freeze, see `RowList`.
    private var content: some View {
        GeometryReader { space in
            let columns = Self.columns(in: space.size.width - 2 * Self.gap)
            RowList {
                if hasHeader {
                    header()
                    placeholder.frame(maxWidth: .infinity).padding(.vertical, 40)
                } else {
                    Color.clear.frame(height: 12)
                }
                if isNumbered {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        numbered(item, index + 1)
                    }
                }
                ForEach(isNumbered ? [] : gridRows(of: columns)) { gridRow in
                    if let heading = gridRow.heading {
                        row(heading)
                    } else {
                        HStack(alignment: .top, spacing: Self.gap) {
                            ForEach(gridRow.items) { row($0).frame(maxWidth: 420, alignment: .top) }
                            ForEach(gridRow.items.count..<max(columns, gridRow.items.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: 420, maxHeight: 1)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Self.gap)
                        .padding(.bottom, Self.gap)
                    }
                }
                more
                if player.video != nil { Color.clear.frame(height: Platform.miniPlayerHeight) }
            }
        }
    }

    @ViewBuilder
    private func numbered(_ item: FeedItem, _ number: Int) -> some View {
        if case .video(let video) = item.kind {
            CompactVideoRow(video: video, number: number, thumbnailWidth: 180, showsMenu: true)
                .padding(.horizontal, 12).padding(.vertical, 7)
        } else {
            row(item)
        }
    }

    private static var gap: CGFloat { 8 }

    private static func columns(in width: CGFloat) -> Int { max(1, Int((width + gap) / (250 + gap))) }

    /// A heading, or as many items as fit next to each other.
    private struct GridRow: Identifiable {
        let id: String
        var heading: FeedItem?
        var items: [FeedItem] = []
    }

    private func gridRows(of columns: Int) -> [GridRow] {
        var rows: [GridRow] = []
        for item in model.items {
            if case .heading = item.kind {
                rows.append(GridRow(id: item.id, heading: item))
            } else if let last = rows.last, last.heading == nil, last.items.count < columns {
                rows[rows.count - 1].items.append(item)
            } else {
                rows.append(GridRow(id: item.id, items: [item]))
            }
        }
        return rows
    }
    #else
    private var content: some View {
        List {
            Group {
                if hasHeader {
                    header()
                    placeholder.frame(maxWidth: .infinity).padding(.vertical, 40)
                }
                ForEach(model.items, content: row)
                more
                if player.video != nil { Color.clear.frame(height: Platform.miniPlayerHeight) }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
    }
    #endif

    @ViewBuilder
    private var more: some View {
        if let token = model.continuation, !model.items.isEmpty {
            MoreRow { try await model.loadMore(source, from: page) }.id(token)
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
                    Button("Try again") { Task { await reload() } }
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
