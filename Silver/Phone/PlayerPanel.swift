import SwiftUI
import WebKit

enum MiniPlayer {
    static let height = Platform.miniPlayerHeight
    static let tabBarHeight: CGFloat = 49
}

/// The watch screen, which shrinks to a bar above the tabs. One view handles
/// both sizes so the video keeps playing in place while it changes.
struct PlayerPanel: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @State private var showsQueue = false

    var body: some View {
        GeometryReader { geometry in
            let expanded = player.isExpanded
            let fullScreen = expanded && geometry.size.width > geometry.size.height
            // Full screen reaches the very edges, past the notch and home bar.
            let insets = fullScreen ? geometry.safeAreaInsets : EdgeInsets()
            let width = geometry.size.width + insets.leading + insets.trailing
            let height = geometry.size.height + insets.top + insets.bottom
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ZStack {
                        ScaledPage(webView: page.webView, isFullScreen: fullScreen)
                        if player.isParked, let video = player.video {
                            Color.black.overlay { VideoThumbnail(video: video, progress: nil, showsBadges: false) }
                                .clipped()
                                .allowsHitTesting(false)
                        }
                        if expanded {
                            PlayerControls(playback: player.playback, isFullScreen: fullScreen, insets: insets)
                        }
                    }
                    .frame(
                        width: expanded ? width : MiniPlayer.height * 16 / 9,
                        height: fullScreen ? height : expanded ? width * 9 / 16 : MiniPlayer.height)
                    .background(Color.black)
                    if !expanded { MiniBar(playback: player.playback) }
                }
                if expanded && !fullScreen {
                    // Starts afresh for each video, but for the open playlist.
                    WatchDetails(showsQueue: $showsQueue).id(player.video?.id)
                    TabStrip()
                }
            }
            .background(Color(.systemBackground))
            .contentShape(Rectangle())
            .onTapGesture { if !expanded { player.isExpanded = true } }
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                let move = drag.translation
                guard expanded, abs(move.height) > max(60, abs(move.width) * 1.5),
                      fullScreen || drag.startLocation.y < width * 9 / 16 else { return }
                switch (fullScreen, move.height > 0) {
                case (true, true): Platform.setFullScreen(false)
                case (false, false): Platform.setFullScreen(true)
                case (false, true): player.isExpanded = false
                case (true, false): break
                }
            })
            .padding(.bottom, expanded ? 0 : MiniPlayer.tabBarHeight)
            .frame(width: width, height: height, alignment: .bottom)
            .offset(x: -insets.leading, y: -insets.top)
            .statusBar(hidden: fullScreen)
            .modifier(HidesHomeBar(isActive: fullScreen))
        }
        .ignoresSafeArea(.keyboard)
    }
}

private struct HidesHomeBar: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        // Phones limited to iOS 15 have a home button instead of a bar.
        if #available(iOS 16, *) {
            content.persistentSystemOverlays(isActive ? .hidden : .automatic)
        } else {
            content
        }
    }
}

private struct MiniBar: View {
    @ObservedObject var playback: Playback
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 0) {
            Group { if let video = player.video { VideoTitle(video: video) } }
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
            WebViewHost { webView }
                .frame(width: width, height: height)
                .scaleEffect(geometry.size.width / width, anchor: .topLeading)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .clipped()
        .allowsHitTesting(false) // Clipping hides the overflow but still catches taps.
    }
}
