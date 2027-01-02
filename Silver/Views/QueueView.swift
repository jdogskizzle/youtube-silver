import SwiftUI

private struct PlaylistKey: EnvironmentKey { static let defaultValue: Playlist? = nil }

extension EnvironmentValues {
    /// Videos opened from within go on with the rest of this playlist.
    var playlist: Playlist? {
        get { self[PlaylistKey.self] }
        set { self[PlaylistKey.self] = newValue }
    }
}

private struct WideKey: EnvironmentKey {
    #if os(macOS)
    static let defaultValue = true
    #else
    static let defaultValue = false
    #endif
}

extension EnvironmentValues {
    /// Whether there is room for several columns, as on the Mac and most of the
    /// time on the iPad.
    var isWide: Bool {
        get { self[WideKey.self] }
        set { self[WideKey.self] = newValue }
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
    /// Leaves less room around the number.
    var isTight = false
    /// Replaces opening it in a tab of its own.
    var onOpen: (() -> Void)?
    @EnvironmentObject private var player: Player
    @Environment(\.playlist) private var playlist
    @Environment(\.isWide) private var isWide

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
                        .frame(width: isTight ? 16 : 24)
                    }
                    HStack(alignment: textAlignment, spacing: showsMenu ? 14 : 10) {
                        VideoThumbnail(video: video, progress: video.progress)
                            .frame(width: thumbnailWidth)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 3) {
                            VideoTitle(video: video).font(titleFont).lineLimit(titleLines)
                                .fixedSize(horizontal: false, vertical: true)
                            Group {
                                if showsMenu {
                                    Text(([video.channelName].compactMap { $0 } + video.details).joined(separator: " · "))
                                } else {
                                    if let name = video.channelName { Text(name).lineLimit(1) }
                                    if !video.details.isEmpty {
                                        // Wraps between the details, not within one.
                                        Text(video.details.map { $0.replacingOccurrences(of: " ", with: "\u{a0}") }
                                            .joined(separator: " · ")).lineLimit(2)
                                    }
                                }
                            }
                            .font(detailFont).foregroundColor(.secondary)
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

    private var titleLines: Int { isWide ? 4 : 2 }
    /// A row as wide as the page looks empty with its text in a corner.
    private var textAlignment: VerticalAlignment { isWide && showsMenu ? .center : .top }
    #if os(macOS)
    private var titleFont: Font { .system(size: showsMenu ? 14 : 12.5, weight: .semibold) }
    private var detailFont: Font { .system(size: showsMenu ? 12 : 11) }
    #else
    private var titleFont: Font { isWide && !showsMenu ? .footnote.weight(.semibold) : .subheadline.weight(.medium) }
    private var detailFont: Font { .caption }
    #endif

    private func open() {
        if Platform.wantsBackground { player.openInBackground(video, in: playlist) }
        else if let onOpen = onOpen { onOpen() }
        else { player.play(video, in: playlist) }
    }
}

/// The playlist that the current tab goes through, with what comes next.
struct QueueView: View {
    /// Nil where it is always in view, in a narrow column beside the video.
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
                                            thumbnailWidth: 120, isTight: isNarrow) { player.go(to: video) }
                                .padding(.horizontal, isNarrow ? 2 : 10).padding(.vertical, 6)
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
                    .onChange(of: current) { video in withAnimation { scroll.scrollTo(video, anchor: .top) } }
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

    private var isNarrow: Bool { onClose == nil }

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
