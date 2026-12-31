import SwiftUI

struct VideoRow: View {
    let video: Video
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { player.play(video) } label: {
                VideoThumbnail(video: video, progress: video.progress)
            }
                .accessibilityLabel(video.title)
                .accessibilityIdentifier("video")
                .contextMenu { actions }
            HStack(alignment: .top, spacing: 12) {
                if video.avatar != nil {
                    Button { openChannel() } label: { Avatar(url: video.avatar, size: 36) }
                        .accessibilityLabel(video.channelName ?? "Channel")
                }
                Button { player.play(video) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(video.title).font(.subheadline.weight(.medium)).lineLimit(2)
                        Text(([video.channelName].compactMap { $0 } + video.details)
                            .joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHidden(true)
                Menu { actions } label: {
                    Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 36)
                }
                .accessibilityLabel("More")
            }
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 18)
    }

    @ViewBuilder
    private var actions: some View {
        Button { player.openInNewTab(video) } label: {
            Label("Open in new tab", systemImage: "plus.square.on.square")
        }
        if video.channel != nil {
            Button { openChannel() } label: { Label("Go to channel", systemImage: "person.circle") }
        }
    }

    private func openChannel() {
        if let channel = video.channel { router.sheet = .channel(channel) }
    }
}

struct VideoThumbnail: View {
    let video: Video
    let progress: Double?

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: video.thumbnail) { $0.resizable().scaledToFill() }
                    placeholder: { Color.clear }
            }
            .clipped()
            // Clipping hides the picture's overflow but it would still catch
            // taps meant for whatever is above or below.
            .allowsHitTesting(false)
            .background { Color(.secondarySystemBackground).contentShape(Rectangle()) }
            .overlay(alignment: .bottomTrailing) {
                if let label = video.isLive ? "LIVE" : video.length {
                    Text(label)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundColor(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(video.isLive ? Color.red : .black.opacity(0.75),
                                    in: RoundedRectangle(cornerRadius: 4))
                        .padding(8)
                }
            }
            .contentShape([.interaction, .contextMenuPreview], Rectangle())
            .overlay(alignment: .bottomLeading) {
                if let progress = progress {
                    GeometryReader { geometry in
                        Color.red.frame(width: geometry.size.width * progress)
                    }
                    .frame(height: 3)
                }
            }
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
