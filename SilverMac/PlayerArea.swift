import SwiftUI
import WebKit

/// The watch page, or a small player in the corner while browsing. One view
/// handles both so the video keeps playing in place while it changes.
struct PlayerArea: View {
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var window: WindowState

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let layout = PlayerLayout(size: size, isExpanded: player.isExpanded, isFullScreen: window.fillsScreen)
            ZStack(alignment: .topLeading) {
                if player.isExpanded, !layout.fillsScreen {
                    WatchPage(videoHeight: layout.video.height, sideWidth: layout.sideWidth)
                        .id(player.video?.id)
                        .menuStyle(.button)
                        .menuIndicator(.hidden)
                }
                video(layout)
                    .frame(width: layout.video.width, height: layout.video.height)
                    .clipShape(RoundedRectangle(cornerRadius: player.isExpanded ? 0 : 10))
                    .shadow(color: .black.opacity(player.isExpanded ? 0 : 0.35), radius: 10, y: 4)
                    .offset(x: layout.video.minX, y: layout.video.minY)
            }
        }
        .ignoresSafeArea(edges: window.fillsScreen && player.isExpanded ? .all : [])
    }

    private func video(_ layout: PlayerLayout) -> some View {
        ZStack {
            Color.black
            PlayerSurface(webView: page.webView)
            if player.isParked, let video = player.video {
                Color.black.overlay { VideoThumbnail(video: video, progress: nil, showsBadges: false) }
                    .allowsHitTesting(false)
            }
            MacPlayerControls(playback: player.playback, isFullScreen: layout.fillsScreen, width: layout.video.width)
        }
    }
}

struct PlayerLayout {
    let video: CGRect
    let fillsScreen: Bool
    /// Zero when the window is too narrow for a second column.
    let sideWidth: CGFloat

    init(size: CGSize, isExpanded: Bool, isFullScreen: Bool) {
        fillsScreen = isExpanded && isFullScreen
        sideWidth = size.width >= 740 && !fillsScreen ? min(480, max(330, size.width * 0.34)) : 0
        if fillsScreen {
            video = CGRect(origin: .zero, size: size)
        } else if isExpanded {
            let width = size.width - sideWidth
            video = CGRect(x: 0, y: 0, width: width, height: min(width * 9 / 16, size.height * 0.7))
        } else {
            let small = CGSize(width: 320, height: 180)
            video = CGRect(x: max(0, size.width - small.width - 16), y: max(0, size.height - small.height - 16),
                           width: small.width, height: small.height)
        }
    }
}

/// Holds the page, letting clicks through to the native controls on top.
private struct PlayerSurface: NSViewRepresentable {
    let webView: WKWebView

    func makeNSView(context: Context) -> Holder {
        let holder = Holder()
        holder.addSubview(webView)
        return holder
    }

    func updateNSView(_ holder: Holder, context: Context) {
        if webView.superview !== holder { holder.addSubview(webView) }
        holder.needsLayout = true
    }

    final class Holder: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard let webView = subviews.first as? WKWebView, bounds.width > 1 else { return }
            webView.frame = bounds
            // The page always believes it is the same width, as on the iPhone.
            webView.pageZoom = bounds.width / YouTubePage.width
        }
    }
}
