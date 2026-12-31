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
                        PageView(webView: page.webView)
                        if expanded { PlayerControls(isFullScreen: fullScreen) }
                    }
                    .frame(
                        width: expanded ? geometry.size.width : MiniPlayer.height * 16 / 9,
                        height: fullScreen ? geometry.size.height
                            : expanded ? geometry.size.width * 9 / 16 : MiniPlayer.height)
                    .background(Color.black)
                    if !expanded { miniBar }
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

    private var miniBar: some View {
        HStack(spacing: 4) {
            Text(player.video?.title ?? "")
                .font(.footnote.weight(.medium)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
            Button { player.togglePlay() } label: {
                Image(systemName: player.state.isPaused ? "play.fill" : "pause.fill")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(player.state.isPaused ? "Play" : "Pause")
            Button { player.close() } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close video")
        }
        .foregroundColor(.primary)
    }
}

struct PageView: UIViewRepresentable {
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
    }
}
