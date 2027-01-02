import SwiftUI

/// What surrounds the video where there is room for a second column. Leaves the
/// place of the video itself empty.
struct WatchPage: View {
    let videoHeight: CGFloat
    /// Zero without a second column.
    let sideWidth: CGFloat
    @EnvironmentObject private var player: Player
    private enum Side { case queue, comments, related }
    /// Nil until chosen, which shows the playlist if there is one.
    @State private var chosen: Side?
    @State private var showsQueue = false

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if sideWidth > 0 {
                    ScrollView { WatchInfoView(onShowComments: nil).padding(6) }
                } else {
                    WatchDetails(showsQueue: $showsQueue)
                }
            }
            .padding(.top, videoHeight)
            if sideWidth > 0 {
                Divider()
                side.frame(width: sideWidth - 1)
            }
        }
        .background(Color(.systemBackground))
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
