import SwiftUI

/// Everything below the video on the watch screen.
struct WatchDetails: View {
    @EnvironmentObject private var player: Player
    @Environment(\.isWide) private var isWide
    @State private var showsComments = false
    /// Kept outside, so the playlist stays open from one video to the next.
    @Binding var showsQueue: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showsQueue, player.list.current?.playlist != nil {
                QueueView { showsQueue = false }
            } else if showsComments, let video = player.video, let token = player.info?.commentsToken {
                CommentsView(videoID: video.id, token: token, count: player.info?.commentCount) {
                    showsComments = false
                }
            } else {
                QueueBar { showsQueue = true }
                RowList {
                    WatchInfoView { showsComments = true }
                    ForEach(player.info?.related ?? []) { video in
                        if Platform.isPad && isWide {
                            CompactVideoRow(video: video, thumbnailWidth: 220, showsMenu: true)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                        } else {
                            VideoRow(video: video)
                        }
                    }
                    if let token = player.info?.relatedToken {
                        MoreRow { try await player.loadMoreRelated() }.id(token)
                    }
                }
            }
        }
        .task { await player.loadInfo() }
    }
}

/// The title, channel, votes and description of the video being watched.
struct WatchInfoView: View {
    /// Nil where the comments are already in view.
    let onShowComments: (() -> Void)?
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var community: CommunityData
    @State private var showsDescription = false
    @State private var votes: Votes?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let video = player.video {
                heading(video)
                if let channel = player.channel { channelRow(channel) }
                actions(video)
            }
            if player.info?.commentsToken != nil, let action = onShowComments { commentsButton(action) }
            if !player.plan.segments.isEmpty { SegmentList(segments: player.plan.segments) }
            if let description = player.info?.description { descriptionBox(description) }
        }
        .padding(12)
        .task(id: settings.values.playback.showsDislikes) {
            guard settings.values.playback.showsDislikes, let id = player.video?.id else { return votes = nil }
            votes = await community.votes(for: id)
        }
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
            Button { router.open(.channel(channel)) } label: {
                HStack {
                    Avatar(url: player.info?.avatar ?? player.video?.avatar, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(channel.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        if let subscribers = player.info?.subscribers {
                            Text(subscribers).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                .accessibilityIdentifier("subscribers")
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("watch-channel")
            if let info = player.info {
                SubscribeButton(channel: channel, said: info.isSubscribed)
            }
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

    private func actions(_ video: Video) -> some View {
        let status = player.info?.likeStatus ?? .none
        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                vote(.like, "hand.thumbsup", "Like",
                     player.info?.likes ?? votes.map { Votes.short($0.likes) }, status)
                Divider().frame(height: 18)
                vote(.dislike, "hand.thumbsdown", "Dislike",
                     votes.map { Votes.short($0.dislikes) }, status)
            }
            .background(Color(.secondarySystemBackground), in: Capsule())
            Button { router.withAccount { router.sheet = .save(video) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "text.badge.plus").accessibilityHidden(true)
                    Text("Save")
                }
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Color(.secondarySystemBackground), in: Capsule())
            }
            Spacer()
        }
        .font(.footnote.weight(.medium))
        .buttonStyle(.plain)
        .disabled(player.info == nil)
    }

    private func vote(
        _ kind: LikeStatus, _ image: String, _ name: String, _ count: String?, _ status: LikeStatus
    ) -> some View {
        Button { router.withAccount { player.rate(status == kind ? .none : kind) } } label: {
            HStack(spacing: 6) {
                Image(systemName: status == kind ? image + ".fill" : image)
                if let count = count { Text(count) }
            }
            .padding(.horizontal, 14).frame(height: 36)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .accessibilityValue(count ?? "")
        .accessibilityAddTraits(status == kind ? .isSelected : [])
    }

    private func commentsButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text("Comments").fontWeight(.medium)
                Text(player.info?.commentCount ?? "").foregroundColor(.secondary)
                Spacer()
                Image(systemName: "chevron.right").foregroundColor(.secondary)
            }
            .font(.footnote)
            .padding(12)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("comments")
    }

    private func descriptionBox(_ description: RichText) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LinkedText(description)
                .lineLimit(showsDescription ? nil : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(showsDescription ? "Show less" : "Show more") { showsDescription.toggle() }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
        }
        .font(.footnote)
        .padding(10)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Text whose links open inside the app where possible.
struct LinkedText: View {
    private let text: AttributedString

    init(_ rich: RichText) {
        var text = AttributedString(rich.text)
        let units = rich.text.utf16
        for link in rich.links {
            guard let from = units.index(units.startIndex, offsetBy: link.start, limitedBy: units.endIndex),
                  let to = units.index(from, offsetBy: link.length, limitedBy: units.endIndex),
                  let start = AttributedString.Index(from, within: text),
                  let end = AttributedString.Index(to, within: text), start < end else { continue }
            text[start..<end].link = link.url
        }
        self.text = text
    }

    var body: some View { Text(text).tint(.blue) }
}

struct SubscribeButton: View {
    let channel: Channel
    /// What the page around it said.
    let said: Bool?
    @EnvironmentObject private var page: YouTubePage
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var subscriptions: Subscriptions
    @State private var confirms = false

    var body: some View {
        let state = subscriptions.state(of: channel, said: said)
        let isSubscribed = state ?? false
        Button {
            router.withAccount { if isSubscribed { confirms = true } else { subscriptions.set(true, channel) } }
        } label: {
            Text(isSubscribed ? "Subscribed" : "Subscribe")
                .font(.footnote.weight(.semibold))
                .foregroundColor(isSubscribed ? .primary : Color(.systemBackground))
                .padding(.horizontal, 14).frame(height: 34)
                .background(isSubscribed ? Color(.secondarySystemFill) : .primary, in: Capsule())
        }
        .buttonStyle(.plain)
        // Rather nothing than a wrong answer until it is known.
        .opacity(state == nil ? 0 : 1)
        .disabled(state == nil)
        .accessibilityHidden(state == nil)
        .task(id: "\(channel.id)-\(page.isSignedIn)-\(page.session)") { await subscriptions.load() }
        .confirmationDialog("Unsubscribe from this channel?", isPresented: $confirms, titleVisibility: .visible) {
            Button("Unsubscribe", role: .destructive) { subscriptions.set(false, channel) }
        }
    }
}
