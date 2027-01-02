import SwiftUI

struct VideoRow: View {
    let video: Video
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.playlist) private var playlist
    @Environment(\.isWide) private var isWide

    var body: some View {
        WithFace(video: video) { details in
            let title = details.face?.title ?? video.title
            if isWide { tile(title, details) } else { row(title, details) }
        }
        .buttonStyle(.plain)
    }

    private func row(_ title: String, _ details: FaceDetails) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: open) {
                VideoThumbnail(video: video, progress: video.progress)
            }
            .accessibilityLabel(title)
            .accessibilityIdentifier("video")
            .contextMenu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) }
            HStack(alignment: .top, spacing: 12) {
                if video.avatar != nil {
                    Button { openChannel() } label: { Avatar(url: video.avatar, size: 36) }
                        .accessibilityLabel(video.channelName ?? "Channel")
                }
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(max(1, settings.values.deArrow.titleLines))
                            .redacted(reason: details.face == nil ? .placeholder : [])
                        Text(([video.channelName].compactMap { $0 } + video.details)
                            .joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHidden(true)
                if details.canSwap, settings.values.deArrow.showsSwapButtonInLists {
                    SwapButton(video: video).labelStyle(.iconOnly)
                        .foregroundColor(.secondary).frame(width: 28, height: 36)
                }
                Menu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 36)
                }
                .accessibilityLabel("More")
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 18)
    }

    /// The title gets the whole width. The buttons share the lines below it.
    private func tile(_ title: String, _ details: FaceDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            picture(details)
            .accessibilityLabel(title)
            .accessibilityIdentifier("video")
            Button(action: open) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(max(1, settings.values.deArrow.titleLines))
                    .fixedSize(horizontal: false, vertical: true)
                    .redacted(reason: details.face == nil ? .placeholder : [])
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityHidden(true)
            .help(title)
            HStack(spacing: 8) {
                if video.avatar != nil {
                    Button { openChannel() } label: { Avatar(url: video.avatar, size: 30) }
                        .accessibilityLabel(video.channelName ?? "Channel")
                }
                VStack(alignment: .leading, spacing: 1) {
                    if let name = video.channelName {
                        Button { openChannel() } label: { Text(name).lineLimit(1) }
                            .disabled(video.channel == nil)
                            .accessibilityHidden(true)
                    }
                    if !video.details.isEmpty {
                        Text(video.details.joined(separator: " · ")).lineLimit(1)
                    }
                }
                .font(.system(size: 12)).foregroundColor(.secondary)
                Spacer(minLength: 0)
                if details.canSwap, settings.values.deArrow.showsSwapButtonInLists {
                    SwapButton(video: video).labelStyle(.iconOnly)
                        .foregroundColor(.secondary).frame(width: Self.buttonWidth, height: 32)
                }
                Menu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                        .foregroundColor(.secondary)
                        .frame(width: Self.buttonWidth, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("More")
            }
        }
        .padding(.bottom, 10)
        #if os(macOS)
        .contextMenu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) }
        #endif
    }

    private func picture(_ details: FaceDetails) -> some View {
        let thumbnail = VideoThumbnail(video: video, progress: video.progress)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        #if os(macOS)
        return Button(action: open) { thumbnail }
        #else
        // Opens the menu when held. A context menu would lift the whole row,
        // with the videos next to this one.
        return Menu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) } label: {
            thumbnail
        } primaryAction: { open() }
        #endif
    }

    /// Fingers need more room than a pointer.
    private static let buttonWidth: CGFloat = Platform.isPad ? 32 : 24

    private func open() {
        if Platform.wantsBackground { player.openInBackground(video, in: playlist) }
        else { player.play(video, in: playlist) }
    }

    private func openChannel() {
        if let channel = video.channel { router.open(.channel(channel)) }
    }
}

/// What the menu of any listed video offers.
struct VideoActions: View {
    let video: Video
    let canSwap: Bool
    /// The one it is listed in, if any.
    var playlist: Playlist?
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { player.openInBackground(video, in: playlist) } label: {
            Label("Open in background tab", systemImage: "plus.square.on.square")
        }
        if player.video != nil {
            Button { player.playInCurrentTab(video, in: playlist) } label: {
                Label("Play in current tab", systemImage: "play.square")
            }
        }
        Button { router.withAccount { player.saveToWatchLater(video) } } label: {
            Label("Save to Watch later", systemImage: "clock")
        }
        Button { router.withAccount { router.sheet = .save(video) } } label: {
            Label("Save to playlist", systemImage: "text.badge.plus")
        }
        if let channel = video.channel {
            Button { router.open(.channel(channel)) } label: {
                Label("Go to channel", systemImage: "person.circle")
            }
        }
        if canSwap { SwapButton(video: video) }
    }
}

struct Avatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() }
            placeholder: { Color(.secondarySystemBackground) }
            .frame(width: size, height: size)
            .clipShape(Circle())
    }
}
