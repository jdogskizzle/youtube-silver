import SwiftUI

struct VideoRow: View {
    let video: Video
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { player.play(video) } label: { thumbnail }
                .accessibilityLabel(video.title)
                .accessibilityIdentifier("video")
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
            }
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 18)
    }

    private func openChannel() {
        if let channel = video.channel { router.sheet = .channel(channel) }
    }

    private var thumbnail: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: video.thumbnail) { $0.resizable().scaledToFill() }
                    placeholder: { Color.clear }
            }
            .clipped()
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
            .overlay(alignment: .bottomLeading) {
                if let progress = video.progress {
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
