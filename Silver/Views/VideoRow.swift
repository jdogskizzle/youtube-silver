import SwiftUI

struct VideoRow: View {
    let video: Video
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        WithFace(video: video) { details in
            let title = details.face?.title ?? video.title
            VStack(alignment: .leading, spacing: 10) {
                Button(action: open) label: {
                    VideoThumbnail(video: video, progress: video.progress)
                }
                .accessibilityLabel(title)
                .accessibilityIdentifier("video")
                .contextMenu { VideoActions(video: video, canSwap: details.canSwap) }
                HStack(alignment: .top, spacing: 12) {
                    if video.avatar != nil {
                        Button { openChannel() } label: { Avatar(url: video.avatar, size: 36) }
                            .accessibilityLabel(video.channelName ?? "Channel")
                    }
                    Button(action: open) label: {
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
                    Menu { VideoActions(video: video, canSwap: details.canSwap) } label: {
                        Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 36)
                    }
                    .accessibilityLabel("More")
                }
                .padding(.horizontal, 12)
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, 18)
    }

    private func open() {
        if Platform.wantsBackground { player.openInBackground(video) } else { player.play(video) }
    }

    private func openChannel() {
        if let channel = video.channel { router.open(.channel(channel)) }
    }
}

/// What the menu of any listed video offers.
struct VideoActions: View {
    let video: Video
    let canSwap: Bool
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        Button { player.openInBackground(video) } label: {
            Label("Open in background tab", systemImage: "plus.square.on.square")
        }
        if player.video != nil {
            Button { player.playInCurrentTab(video) } label: {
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
