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
                    WatchDetails()
                    TabStrip()
                }
            }
            .background(Color(.systemBackground))
            .contentShape(Rectangle())
            .onTapGesture { if !expanded { player.isExpanded = true } }
            .gesture(DragGesture(minimumDistance: 30).onEnded { drag in
                if expanded && !fullScreen && drag.translation.height > 80
                    && drag.startLocation.y < width * 9 / 16 {
                    player.isExpanded = false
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
    @EnvironmentObject private var settings: SettingsStore
    @State private var showsDescription = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let video = player.video { heading(video) }
                if let channel = player.channel { channelRow(channel) }
                if !player.plan.segments.isEmpty { SegmentList(segments: player.plan.segments) }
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

    private func heading(_ video: Video) -> some View {
        WithFace(video: video) { details in
            VStack(alignment: .leading, spacing: 6) {
                if let label = player.plan.label { CategoryPill(category: label) }
                HStack(alignment: .top) {
                    Text(details.face?.title ?? video.title)
                        .font(.headline)
                        .redacted(reason: details.face == nil ? .placeholder : [])
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("watch-title")
                    if details.canSwap {
                        SwapButton(video: video).labelStyle(.iconOnly).foregroundColor(.secondary)
                    }
                }
                Text((player.info?.details ?? video.details).joined(separator: " · "))
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func channelRow(_ channel: Channel) -> some View {
        HStack {
            Button { router.sheet = .channel(channel) } label: {
                HStack {
                    Avatar(url: player.info?.avatar ?? player.video?.avatar, size: 36)
                    Text(channel.name).font(.subheadline.weight(.medium))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Toggle("SponsorBlock on this channel",
                       isOn: enabled(channel, \.sponsorBlock.disabledChannels))
                Toggle("DeArrow on this channel", isOn: enabled(channel, \.deArrow.disabledChannels))
            } label: {
                Image(systemName: "ellipsis").foregroundColor(.secondary).frame(width: 40, height: 36)
            }
            .accessibilityLabel("Channel options")
        }
    }

    private func enabled(
        _ channel: Channel, _ list: WritableKeyPath<AppSettings, [String: String]>
    ) -> Binding<Bool> {
        Binding(
            get: { settings.values[keyPath: list][channel.id] == nil },
            set: { settings.values[keyPath: list][channel.id] = $0 ? nil : channel.name })
    }
}
