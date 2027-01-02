import Foundation

struct Channel: Identifiable, Hashable, Codable {
    let id: String
    let name: String
}

struct Video: Identifiable, Equatable, Codable {
    let id: String
    var title: String
    var channel: Channel?
    var channelName: String?
    var avatar: URL?
    var length: String?
    var isLive = false
    /// Optional so that tabs saved before this existed still load.
    var isUpcoming: Bool?
    /// Views and age, ready to display.
    var details: [String] = []
    /// How much has been watched already, from 0 to 1.
    var progress: Double?
    /// Where YouTube would go on with it.
    var resumeTime: Double?

    /// The length as a number, from text such as "1:05:48".
    var seconds: Double? {
        let parts = (length ?? "").split(separator: ":").map { Double($0) }
        guard parts.count > 1, !parts.contains(nil) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }

    // This size exists for every video.
    var thumbnail: URL { URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")! }
}

/// A channel identity the signed-in person can use YouTube as.
struct Account: Identifiable, Equatable {
    let name: String
    let handle: String?
    let avatar: URL?
    let isSelected: Bool
    /// Opening this switches to the account. Relative to youtube.com.
    let switchPath: String?

    var id: String { (handle ?? "") + name + (switchPath ?? "") }
}

struct ChannelSummary: Identifiable, Equatable {
    let channel: Channel
    var avatar: URL?
    var detail: String?
    var hasNew = false

    var id: String { channel.id }
}

struct Playlist: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    var detail: String?
    var thumbnail: URL?

    /// What a tab keeps of it. The rest can change.
    var bare: Playlist { Playlist(id: id, title: title) }

    static let watchLater = Playlist(id: "WL", title: "Watch later")
    static let liked = Playlist(id: "LL", title: "Liked videos")
}

struct FeedItem: Identifiable, Equatable {
    enum Kind: Equatable {
        case video(Video)
        case playlist(Playlist)
        case channel(ChannelSummary)
        /// Titles the items after it. The playlist, if any, holds all of them.
        case heading(String, Playlist?)
    }

    let id: String
    let kind: Kind
}

struct FeedPage {
    var items: [FeedItem]
    /// A playlist's or channel's own name.
    var title: String?
    var continuation: String?
    /// Set when the page belongs to a channel.
    var header: ChannelHeader?
    /// Continuations for a channel's newest, most viewed and oldest videos.
    var sorts: [String] = []
    /// The subscribed channels listed above the subscriptions feed.
    var subscriptions: [ChannelSummary] = []

    var videos: [Video] {
        items.compactMap { if case .video(let video) = $0.kind { return video } else { return nil } }
    }
}

struct ChannelHeader: Equatable {
    let name: String
    var avatar: URL?
    var banner: URL?
    /// Such as the handle, subscribers and number of videos.
    var details: [String]
    /// Nil if YouTube did not say, as when signed out.
    var isSubscribed: Bool?
}

enum LikeStatus: String {
    case like = "LIKE", dislike = "DISLIKE", none = "INDIFFERENT"
}

/// A playlist the video can be saved to.
struct SaveOption: Identifiable, Equatable {
    let id: String
    let title: String
    var isSaved: Bool
}

/// Counts from Return YouTube Dislike.
struct Votes: Equatable {
    let likes: Int
    let dislikes: Int

    init?(_ json: JSON) {
        guard let likes = json["likes"].double, let dislikes = json["dislikes"].double else { return nil }
        self.likes = Int(likes)
        self.dislikes = Int(dislikes)
    }

    static func short(_ count: Int) -> String {
        for (size, unit) in [(1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")] where count >= size {
            let value = Double(count) / Double(size)
            // Rounds down, as YouTube does.
            return value < 10 ? String(format: "%.1f", (value * 10).rounded(.down) / 10)
                .replacingOccurrences(of: ".0", with: "") + unit : "\(Int(value))\(unit)"
        }
        return "\(count)"
    }
}

struct WatchInfo {
    var title: String?
    var channel: Channel?
    var avatar: URL?
    /// Such as "4.57M subscribers". Nil if the channel hides it.
    var subscribers: String?
    var details: [String]
    var description: RichText?
    var related: [Video]
    /// Fetches more related videos.
    var relatedToken: String?
    var likes: String?
    var likeStatus = LikeStatus.none
    /// Nil if YouTube did not say.
    var isSubscribed: Bool?
    var commentCount: String?
    /// Fetches the comments. Nil if they are turned off.
    var commentsToken: String?
}
