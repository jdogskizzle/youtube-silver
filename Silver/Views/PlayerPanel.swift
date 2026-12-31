import SwiftUI
import WebKit

enum MiniPlayer {
    static let height: CGFloat = 64
    static let tabBarHeight: CGFloat = 49
}

/// The watch screen, which shrinks to a bar above the tabs. One view handles
/// both sizes so the video keeps playing in place while it changes.
struct PlayerPanel: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player

    var body: some View {
        GeometryReader { geometry in
            let expanded = player.isExpanded
            let fullScreen = expanded && geometry.size.width > geometry.size.height
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ZStack {
                        ScaledPage(webView: page.webView, isFullScreen: fullScreen)
                        if player.isParked { poster }
                        if expanded { PlayerControls(playback: player.playback, isFullScreen: fullScreen) }
                    }
                    .frame(
                        width: expanded ? geometry.size.width : MiniPlayer.height * 16 / 9,
                        height: fullScreen ? geometry.size.height
                            : expanded ? geometry.size.width * 9 / 16 : MiniPlayer.height)
                    .background(Color.black)
                    if !expanded { MiniBar(playback: player.playback) }
                }
                if expanded && !fullScreen { WatchDetails() }
            }
            .background(Color(.systemBackground))
            .contentShape(Rectangle())
            .onTapGesture { if !expanded { player.isExpanded = true } }
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                if expanded && !fullScreen && drag.translation.height > 80
                    && drag.startLocation.y < geometry.size.width * 9 / 16 {
                    player.isExpanded = false
                }
            })
            .padding(.bottom, expanded ? 0 : MiniPlayer.tabBarHeight)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .background { if fullScreen { Color.black.ignoresSafeArea() } }
            .statusBar(hidden: fullScreen)
        }
        .ignoresSafeArea(.keyboard)
    }

    private var poster: some View {
        Color.black.overlay {
            AsyncImage(url: player.video?.thumbnail) { $0.resizable().scaledToFill() }
                placeholder: { Color.clear }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

private struct MiniBar: View {
    @ObservedObject var playback: Playback
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 0) {
            Text(player.video?.title ?? "")
                .font(.footnote.weight(.medium)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
            Button { player.togglePlay() } label: {
                Image(systemName: playback.state.isPaused ? "play.fill" : "pause.fill")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(playback.state.isPaused ? "Play" : "Pause")
            TabsButton()
            Button { player.list.currentID.map(player.close) } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close tab")
        }
        .foregroundColor(.primary)
    }
}

/// Shrinks the page visually while its own idea of its size stays large.
private struct ScaledPage: View {
    let webView: WKWebView
    let isFullScreen: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = YouTubePage.width
            let height = isFullScreen
                ? width * geometry.size.height / max(geometry.size.width, 1) : width * 9 / 16
            PageView(webView: webView)
                .frame(width: width, height: height)
                .scaleEffect(geometry.size.width / width, anchor: .topLeading)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .clipped()
        .allowsHitTesting(false) // Clipping hides the overflow but still catches taps.
    }
}

private struct PageView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct WatchDetails: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @State private var showsDescription = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(player.info?.title ?? player.video?.title ?? "")
                        .font(.headline)
                        .accessibilityIdentifier("watch-title")
                    Text((player.info?.details ?? player.video?.details ?? []).joined(separator: " · "))
                        .font(.caption).foregroundColor(.secondary)
                }
                if let channel = player.info?.channel ?? player.video?.channel {
                    Button { router.sheet = .channel(channel) } label: {
                        HStack {
                            Avatar(url: player.info?.avatar ?? player.video?.avatar, size: 36)
                            Text(channel.name).font(.subheadline.weight(.medium))
                        }
                    }
                    .buttonStyle(.plain)
                }
                if let description = player.info?.description {
                    Text(description)
                        .font(.footnote)
                        .lineLimit(showsDescription ? nil : 3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .onTapGesture { showsDescription.toggle() }
                }
            }
            .padding(12)
            LazyVStack(spacing: 0) {
                ForEach(player.info?.related ?? []) { VideoRow(video: $0) }
            }
        }
        .id(player.video?.id) // Starts at the top for each video.
        .task(id: player.video?.id) { await player.loadInfo() }
    }
}
