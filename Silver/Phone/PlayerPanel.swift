import SwiftUI
import WebKit

enum MiniPlayer {
    static let height: CGFloat = 64
    static let tabBarHeight: CGFloat = 49
}

/// The watch screen, which shrinks to a bar above the tabs, or to a small player
/// in the corner beside the sidebar. One view handles all of these so the video
/// keeps playing in place while it changes.
struct PlayerPanel: View {
    /// What the iPad's sidebar takes up, or nil in the iPhone's layout.
    let sidebar: CGFloat?
    /// The iPad's own choice. The iPhone goes by how it is held.
    @Binding var fillsScreen: Bool
    let showSidebar: () -> Void
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @State private var showsQueue = false

    var body: some View {
        GeometryReader { geometry in
            let expanded = player.isExpanded
            let fullScreen = expanded
                && (Platform.isPad ? fillsScreen : geometry.size.width > geometry.size.height)
            // Full screen reaches the very edges, past the notch and home bar.
            let insets = fullScreen ? geometry.safeAreaInsets : EdgeInsets()
            let screen = CGSize(
                width: geometry.size.width + insets.leading + insets.trailing,
                height: geometry.size.height + insets.top + insets.bottom)
            let layout = PanelLayout(screen: screen, sidebar: sidebar, isExpanded: expanded, isFullScreen: fullScreen)
            let isCorner = !expanded && sidebar != nil
            ZStack(alignment: .topLeading) {
                if expanded && !fullScreen {
                    if sidebar != nil {
                        WatchPage(videoHeight: layout.video.height, sideWidth: layout.side).id(player.video?.id)
                    } else {
                        VStack(spacing: 0) {
                            // Starts afresh for each video, but for the open playlist.
                            WatchDetails(showsQueue: $showsQueue).id(player.video?.id)
                            TabStrip()
                        }
                        .padding(.top, layout.video.height)
                    }
                } else if !expanded && sidebar == nil {
                    MiniBar(playback: player.playback)
                        .frame(height: layout.panel.height)
                        .padding(.leading, layout.video.width)
                }
                ZStack {
                    ScaledPage(webView: page.webView, isFullScreen: fullScreen)
                    if player.isParked, let video = player.video {
                        Color.black.overlay { VideoThumbnail(video: video, progress: nil, showsBadges: false) }
                            .clipped()
                            .allowsHitTesting(false)
                    }
                    if expanded {
                        PlayerControls(
                            playback: player.playback, isFullScreen: fullScreen, insets: insets,
                            setFullScreen: setFullScreen, showSidebar: sidebar == 0 ? showSidebar : nil)
                    } else if isCorner {
                        CornerControls(playback: player.playback)
                    }
                }
                .frame(width: layout.video.width, height: layout.video.height)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: isCorner ? 10 : 0))
                .shadow(color: .black.opacity(isCorner ? 0.35 : 0), radius: 10, y: 4)
            }
            .frame(width: layout.panel.width, height: layout.panel.height, alignment: .topLeading)
            .background(isCorner ? Color.clear : Color(.systemBackground))
            .contentShape(Rectangle())
            .onTapGesture { if !expanded { player.isExpanded = true } }
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                let move = drag.translation, start = drag.startLocation
                guard expanded, abs(move.height) > max(60, abs(move.width) * 1.5),
                      fullScreen || (start.y < layout.video.height && start.x < layout.video.width) else { return }
                switch (fullScreen, move.height > 0) {
                case (true, true): setFullScreen(false)
                case (false, false): setFullScreen(true)
                case (false, true): player.isExpanded = false
                case (true, false): break
                }
            })
            .padding(.bottom, layout.bottom)
            .padding(.trailing, isCorner ? 16 : 0)
            .frame(width: screen.width, height: screen.height, alignment: isCorner || sidebar != nil ? .bottomTrailing : .bottom)
            .offset(x: -insets.leading, y: -insets.top)
            .statusBar(hidden: fullScreen)
            .modifier(HidesHomeBar(isActive: fullScreen))
        }
        .ignoresSafeArea(.keyboard)
        .onChange(of: player.isExpanded && player.video != nil) { if !$0 { fillsScreen = false } }
    }

    private func setFullScreen(_ isOn: Bool) {
        if Platform.isPad { fillsScreen = isOn } else { Platform.setFullScreen(isOn) }
    }
}

private struct PanelLayout {
    let panel: CGSize
    let video: CGSize
    /// The width of the second column, if there is one.
    var side: CGFloat = 0
    /// How far it stays above the bottom of the screen.
    var bottom: CGFloat = 0

    init(screen: CGSize, sidebar: CGFloat?, isExpanded: Bool, isFullScreen: Bool) {
        if isFullScreen {
            panel = screen
            video = screen
        } else if isExpanded {
            panel = CGSize(width: screen.width - (sidebar ?? 0), height: screen.height)
            if sidebar != nil, panel.width >= 740, screen.width > screen.height {
                side = min(480, max(330, panel.width * 0.34))
            }
            video = CGSize(width: panel.width - side, height: (panel.width - side) * 9 / 16)
        } else if sidebar != nil {
            video = CGSize(width: 320, height: 180)
            panel = video
            bottom = 16
        } else {
            panel = CGSize(width: screen.width, height: MiniPlayer.height)
            video = CGSize(width: MiniPlayer.height * 16 / 9, height: MiniPlayer.height)
            bottom = MiniPlayer.tabBarHeight
        }
    }
}

/// On the small player in the corner. A tap anywhere else opens the video.
private struct CornerControls: View {
    @ObservedObject var playback: Playback
    @EnvironmentObject private var player: Player

    var body: some View {
        ZStack {
            button("xmark", "Close video") { player.list.currentID.map(player.close) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            button(playback.state.isPaused ? "play.fill" : "pause.fill",
                   playback.state.isPaused ? "Play" : "Pause") { player.togglePlay() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .buttonStyle(.plain)
    }

    private func button(_ image: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: image).font(.subheadline.weight(.bold)).foregroundColor(.white)
                .frame(width: 32, height: 32)
                .background(Color.black.opacity(0.6), in: Circle())
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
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
