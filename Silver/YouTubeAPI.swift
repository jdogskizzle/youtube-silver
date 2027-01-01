import Foundation

enum FeedSource: Hashable {
    case home, subscriptions, history
    case channel(String)
    case channelHome(String)
    case playlist(String)
    /// A continuation, such as a channel's videos in another order.
    case token(String)
    case search(String)

    var needsAccount: Bool { [.home, .subscriptions, .history, .playlist("WL"), .playlist("LL")].contains(self) }
}

extension YouTubePage {
    func feed(_ source: FeedSource, continuation: String? = nil) async throws -> FeedPage {
        let endpoint: String
        var body: [String: Any]
        switch source {
        case .home: (endpoint, body) = ("browse", ["browseId": "FEwhat_to_watch"])
        case .subscriptions: (endpoint, body) = ("browse", ["browseId": "FEsubscriptions"])
        case .history: (endpoint, body) = ("browse", ["browseId": "FEhistory"])
        case .channel(let id):
            // The parameter selects the channel's Videos tab.
            (endpoint, body) = ("browse", ["browseId": id, "params": "EgZ2aWRlb3PyBgQKAjoA"])
        case .channelHome(let id):
            (endpoint, body) = ("browse", ["browseId": id, "params": "EghmZWF0dXJlZPIGBAoCMgA%3D"])
        case .playlist(let id): (endpoint, body) = ("browse", ["browseId": "VL" + id])
        case .token(let token): (endpoint, body) = ("browse", ["continuation": token])
        case .search(let query): (endpoint, body) = ("search", ["query": query])
        }
        if let continuation = continuation { body = ["continuation": continuation] }
        let response = try await request(endpoint, body)
        if case .channelHome = source {
            return Parser.channelHome(response, part: continuation == nil ? "" : UUID().uuidString)
        }

        var page = Parser.feed(response, includesAll: endpoint == "search")
        if source == .subscriptions { page.subscriptions = Parser.channels(response) }
        if case .channel(let id) = source, let name = page.header?.name {
            // Videos on a channel's own page do not repeat whose they are.
            page.items = page.items.map { item in
                guard case .video(var video) = item.kind, video.channel == nil else { return item }
                video.channel = Channel(id: id, name: name)
                return FeedItem(id: item.id, kind: .video(video))
            }
        }
        if page.items.isEmpty, continuation == nil, isSignedIn { noteUnread(source, response) }
        return page
    }

    private func noteUnread(_ what: Any, _ response: JSON) {
        record(.unread, detail: "\(what): \(Parser.outline(response).prefix(600))")
    }

    func accountList() async throws -> [Account] {
        Parser.accounts(try await request("account/accounts_list", [
            "requestType": "ACCOUNTS_LIST_REQUEST_TYPE_CHANNEL_SWITCHER",
            "callCircumstance": "SWITCHING_USERS_FULL",
        ]))
    }

    func watchInfo(_ id: String) async throws -> WatchInfo {
        Parser.watch(try await request("next", ["videoId": id]))
    }

    func moreRelated(_ token: String) async throws -> FeedPage {
        Parser.feed(try await request("next", ["continuation": token]))
    }

    // MARK: Library

    /// Every subscribed channel.
    func subscribedChannels() async throws -> [ChannelSummary] {
        var response = try await request("browse", ["browseId": "FEchannels"])
        var channels = Parser.channels(response)
        if channels.isEmpty {
            noteUnread("channels", response)
            return Parser.channels(try await request("guide", [:]))
        }
        for _ in 0..<20 {
            guard let token = Parser.feed(response).continuation else { break }
            response = try await request("browse", ["continuation": token])
            let known = Set(channels.map(\.id))
            let more = Parser.channels(response).filter { !known.contains($0.id) }
            if more.isEmpty { break }
            channels += more
        }
        return channels
    }

    /// The person's own playlists and those they saved from others.
    func libraryPlaylists() async throws -> [Playlist] {
        // Each source can lack some, so neither failing hides the other.
        async let library = try? request("browse", ["browseId": "FElibrary"])
        async let pages = try? request("browse", ["browseId": "FEplaylist_aggregation"])
        async let own = try? saveOptions(for: nil)
        let responses = [await library, await pages].compactMap { $0 }
        let options = await own ?? []
        if responses.isEmpty && options.isEmpty { throw PageError("Your playlists did not load.") }
        var seen: Set<String> = [Playlist.watchLater.id, Playlist.liked.id]
        let found = responses.flatMap(Parser.playlists)
            + options.map { Playlist(id: $0.id, title: $0.title) }
        if found.isEmpty, let library = responses.first { noteUnread("library", library) }
        return found.filter { seen.insert($0.id).inserted }
    }

    /// Where a video can be saved, and whether it already is.
    func saveOptions(for videoID: String?) async throws -> [SaveOption] {
        let response = try await request("playlist/get_add_to_playlist", [
            "videoIds": [videoID ?? "dQw4w9WgXcQ"], "excludeWatchLater": false,
        ])
        let options = Parser.saveOptions(response)
        if options.isEmpty { noteUnread("save options", response) }
        return options
    }

    func setSaved(_ saved: Bool, _ videoID: String, in playlistID: String) async throws {
        try await edit("browse/edit_playlist", ["playlistId": playlistID, "actions": [saved
            ? ["action": "ACTION_ADD_VIDEO", "addedVideoId": videoID]
            : ["action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID", "removedVideoId": videoID]]])
    }

    /// New playlists start private.
    func createPlaylist(_ title: String, with videoID: String) async throws {
        try await edit("playlist/create", [
            "title": title, "privacyStatus": "PRIVATE", "videoIds": [videoID],
        ])
    }

    // MARK: Taking part

    func rate(_ videoID: String, _ status: LikeStatus) async throws {
        let endpoint: String
        switch status {
        case .like: endpoint = "like/like"
        case .dislike: endpoint = "like/dislike"
        case .none: endpoint = "like/removelike"
        }
        try await edit(endpoint, ["target": ["videoId": videoID]])
    }

    func setSubscribed(_ subscribed: Bool, to channelID: String) async throws {
        try await edit("subscription/" + (subscribed ? "subscribe" : "unsubscribe"), ["channelIds": [channelID]])
    }

    func comments(_ token: String) async throws -> CommentPage {
        Parser.comments(try await request("next", ["continuation": token]))
    }

    func postComment(_ text: String, token: String) async throws {
        try await edit("comment/create_comment", ["createCommentParams": token, "commentText": text])
    }

    /// Sends a change once. Unlike reading, repeating one could apply it twice.
    private func edit(_ endpoint: String, _ body: [String: Any]) async throws {
        let response = try await request(endpoint, body, retries: false)
        if let status = response["status"].string, status != "STATUS_SUCCEEDED" {
            throw PageError("YouTube refused the change.")
        }
    }

    // MARK: Links

    /// Asks YouTube which channel, video or playlist an address leads to.
    func resolve(_ url: URL) async throws -> LinkTarget {
        let endpoint = try await request("navigation/resolve_url", ["url": url.absoluteString])["endpoint"]
        if let id = endpoint["watchEndpoint"]["videoId"].string { return .video(id, time: nil) }
        let id = endpoint["browseEndpoint"]["browseId"].string ?? ""
        if id.hasPrefix("UC") { return .channel(id) }
        if id.hasPrefix("VL") { return .playlist(String(id.dropFirst(2))) }
        return .web(url)
    }
}
