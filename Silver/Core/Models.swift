import Foundation

struct Channel: Identifiable, Equatable, Codable {
    let id: String
    let name: String
}

struct Video: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    var channel: Channel?
    var channelName: String?
    var avatar: URL?
    var length: String?
    var isLive = false
    /// Views and age, ready to display.
    var details: [String] = []
    /// How much has been watched already, from 0 to 1.
    var progress: Double?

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

struct FeedPage {
    var videos: [Video]
    var continuation: String?
}

struct WatchInfo {
    var title: String?
    var channel: Channel?
    var avatar: URL?
    var details: [String]
    var description: String?
    var related: [Video]
}
