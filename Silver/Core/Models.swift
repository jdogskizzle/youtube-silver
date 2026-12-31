import Foundation

struct Channel: Identifiable, Equatable {
    let id: String
    let name: String
}

struct Video: Identifiable, Equatable {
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
