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
            let layout = PlayerLayout(size: size, isExpanded: player.isExpanded, isFullScreen: window.isFullScreen)
            ZStack(alignment: .topLeading) {
                if player.isExpanded, !layout.fillsScreen {
                    WatchPage(layout: layout).id(player.video?.id)
                }
                video(layout)
                    .frame(width: layout.video.width, height: layout.video.height)
                    .clipShape(RoundedRectangle(cornerRadius: player.isExpanded ? 0 : 10))
                    .shadow(color: .black.opacity(player.isExpanded ? 0 : 0.35), radius: 10, y: 4)
                    .offset(x: layout.video.minX, y: layout.video.minY)
            }
        }
        .ignoresSafeArea(edges: window.isFullScreen && player.isExpanded ? .all : [])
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

private struct WatchPage: View {
    let layout: PlayerLayout
    @EnvironmentObject private var player: Player
    private enum Side { case queue, comments, related }
    /// Nil until chosen, which shows the playlist if there is one.
    @State private var chosen: Side?
    @State private var showsQueue = false

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if layout.sideWidth > 0 {
                    ScrollView { WatchInfoView(onShowComments: nil).padding(6) }
                } else {
                    WatchDetails(showsQueue: $showsQueue)
                }
            }
            .padding(.top, layout.video.height)
            if layout.sideWidth > 0 {
                Divider()
                side.frame(width: layout.sideWidth - 1)
            }
        }
        .background(Color(.systemBackground))
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .task { await player.loadInfo() }
    }

    private var hasQueue: Bool { player.list.current?.playlist != nil }
    private var shown: Side { chosen ?? (hasQueue ? .queue : .comments) }

    private var side: some View {
        VStack(spacing: 0) {
            Picker("Beside the video", selection: Binding(get: { shown }, set: { chosen = $0 })) {
                if hasQueue { Text("Playlist").tag(Side.queue) }
                Text("Comments").tag(Side.comments)
                Text("Related").tag(Side.related)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            if shown == .queue, hasQueue {
                QueueView(onClose: nil)
            } else if shown == .related {
                RowList {
                    Group {
                        ForEach(player.info?.related ?? []) { CompactVideoRow(video: $0) }
                        if let token = player.info?.relatedToken {
                            MoreRow { try await player.loadMoreRelated() }.id(token)
                        }
                    }
                    .padding(.vertical, 6)
                }
            } else if let video = player.video, let token = player.info?.commentsToken {
                CommentsView(videoID: video.id, token: token, count: player.info?.commentCount, onClose: nil)
            } else {
                Group {
                    if player.info == nil { ProgressView() } else { Text("No comments").foregroundColor(.secondary) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
