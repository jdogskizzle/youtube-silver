import SwiftUI

private struct PlaylistKey: EnvironmentKey { static let defaultValue: Playlist? = nil }

extension EnvironmentValues {
    /// Videos opened from within go on with the rest of this playlist.
    var playlist: Playlist? {
        get { self[PlaylistKey.self] }
        set { self[PlaylistKey.self] = newValue }
    }
}

/// A video on a single line, with its thumbnail on the left.
struct CompactVideoRow: View {
    let video: Video
    /// Its place in a playlist.
    var number: Int?
    var isCurrent = false
    var thumbnailWidth: CGFloat = 150
    var showsMenu = false
    var showsDetails = true
    /// Replaces opening it in a tab of its own.
    var onOpen: (() -> Void)?
    @EnvironmentObject private var player: Player
    @Environment(\.playlist) private var playlist

    var body: some View {
        WithFace(video: video) { details in
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let number = number {
                        Group {
                            if isCurrent { Image(systemName: "play.fill") } else { Text("\(number)") }
                        }
                        .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: showsDetails ? 24 : 16)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        VideoThumbnail(video: video, progress: video.progress)
                            .frame(width: thumbnailWidth)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            VideoTitle(video: video).font(titleFont).lineLimit(showsDetails ? 2 : 3)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(video.channelName ?? "")
                                .font(.caption).foregroundColor(.secondary).lineLimit(1)
                            if showsDetails {
                                Text(video.details.joined(separator: " · "))
                                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: open)
                .contextMenu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier(number == nil ? "related-video" : "playlist-video")
                if showsMenu {
                    Menu { VideoActions(video: video, canSwap: details.canSwap, playlist: playlist) } label: {
                        Image(systemName: "ellipsis").rotationEffect(.degrees(90))
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More")
                }
            }
        }
    }

    private var titleFont: Font {
        #if os(macOS)
        .callout.weight(.medium)
        #else
        .subheadline.weight(.medium)
        #endif
    }

    private func open() {
        if Platform.wantsBackground { player.openInBackground(video, in: playlist) }
        else if let onOpen = onOpen { onOpen() }
        else { player.play(video, in: playlist) }
    }
}

/// The playlist that the current tab goes through, with what comes next.
struct QueueView: View {
    #if os(macOS)
    private static let isNarrow = true // It stands beside the video.
    #else
    private static let isNarrow = false
    #endif
    /// Nil where it is always in view.
    let onClose: (() -> Void)?
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router

    var body: some View {
        if let queue = player.queue, let current = player.video?.id {
            VStack(spacing: 0) {
                heading(queue, current)
                Divider()
                ScrollViewReader { scroll in
                    RowList {
                        ForEach(Array(queue.videos.enumerated()), id: \.element.id) { index, video in
                            CompactVideoRow(video: video, number: index + 1, isCurrent: video.id == current,
                                            thumbnailWidth: Self.isNarrow ? 92 : 120,
                                            showsDetails: !Self.isNarrow) { player.go(to: video) }
                                .padding(.horizontal, Self.isNarrow ? 2 : 10).padding(.vertical, 6)
                                .background(video.id == current ? Color(.secondarySystemFill) : .clear)
                                .id(video.id)
                        }
                        if let token = queue.continuation {
                            MoreRow { try await player.loadMoreOfQueue() }.id(token)
                        }
                    }
                    .environment(\.playlist, queue.playlist)
                    .onAppear {
                        // The list has no rows to scroll to until it is drawn.
                        DispatchQueue.main.async { scroll.scrollTo(current, anchor: .top) }
                    }
                }
            }
        } else {
            Group {
                if let error = player.queueError {
                    Text(error).foregroundColor(.secondary).multilineTextAlignment(.center).padding()
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func heading(_ queue: PlaylistQueue, _ current: String) -> some View {
        HStack(spacing: 0) {
            Button { router.open(.playlist(queue.playlist)) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(queue.playlist.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(queue.place(of: current)).font(.caption).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Opens the playlist")
            if let onClose = onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark").frame(width: 40, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Close playlist")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 12)
        .padding(.vertical, onClose == nil ? 8 : 2)
    }
}

/// Tells what comes next in the playlist and opens the whole of it.
struct QueueBar: View {
    let onOpen: () -> Void
    @EnvironmentObject private var player: Player

    var body: some View {
        if let queue = player.queue, let current = player.video?.id {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    Image(systemName: "list.and.film").foregroundColor(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        if let next = player.next {
                            HStack(spacing: 4) {
                                Text("Next:").foregroundColor(.secondary)
                                VideoTitle(video: next).font(.footnote.weight(.medium))
                            }
                            .font(.footnote).lineLimit(1)
                        } else {
                            Text("Last video").font(.footnote.weight(.medium))
                        }
                        Text("\(queue.playlist.title) · \(queue.place(of: current))")
                            .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Color(.secondarySystemBackground))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("queue")
        }
    }
}
