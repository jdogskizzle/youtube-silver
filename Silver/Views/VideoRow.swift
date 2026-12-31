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
                Button { player.play(video) } label: {
                    VideoThumbnail(video: video, progress: video.progress)
                }
                .accessibilityLabel(title)
                .accessibilityIdentifier("video")
                .contextMenu { actions(details) }
                HStack(alignment: .top, spacing: 12) {
                    if video.avatar != nil {
                        Button { openChannel() } label: { Avatar(url: video.avatar, size: 36) }
                            .accessibilityLabel(video.channelName ?? "Channel")
                    }
                    Button { player.play(video) } label: {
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
                    Menu { actions(details) } label: {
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

    @ViewBuilder
    private func actions(_ details: FaceDetails) -> some View {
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
        if video.channel != nil {
            Button { openChannel() } label: { Label("Go to channel", systemImage: "person.circle") }
        }
        if details.canSwap { SwapButton(video: video) }
    }

    private func openChannel() {
        if let channel = video.channel { router.open(.channel(channel)) }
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
