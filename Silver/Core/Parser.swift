import Foundation

enum Parser {
    private static let classic: Set<String> = [
        "videoWithContextRenderer", "compactVideoRenderer", "videoRenderer", "playlistVideoRenderer",
        "channelFeaturedVideoRenderer",
    ]

    private static let playlistKeys: Set<String> = [
        "compactPlaylistRenderer", "playlistRenderer", "gridPlaylistRenderer",
    ]
    private static let channelKeys: Set<String> = [
        "channelListSubMenuAvatarRenderer", "channelListItemRenderer", "compactChannelRenderer",
        "channelRenderer", "guideEntryRenderer",
    ]

    /// Reads any page that lists videos. Playlists and channels among them are
    /// left out unless asked for.
    static func feed(_ response: JSON, includesAll: Bool = false) -> FeedPage {
        // Headers and pop-up panels hold unrelated items, so skip them.
        let sections = ["contents", "onResponseReceivedCommands",
                        "onResponseReceivedActions", "onResponseReceivedEndpoints"]
            .map { response[$0] }
        var seen = Set<String>()
        let items = sections.flatMap { list in
            includesAll ? self.items(in: list) : videos(in: list).map { FeedItem(id: $0.id, kind: .video($0)) }
        }
        return FeedPage(
            items: items.filter { seen.insert($0.id).inserted },
            title: response["header"].first("pageTitle").string
                ?? response["metadata"]["playlistMetadataRenderer"]["title"].string
                ?? response["microformat"].first("title").text?.replacingOccurrences(
                    of: " - YouTube", with: "", options: [.anchored, .backwards]),
            continuation: sections.compactMap(continuation).last,
            header: channelHeader(response), sorts: sorts(response))
    }

    /// Where the list goes on. Pop-up panels have lists of their own.
    private static func continuation(_ list: JSON) -> String? {
        list.all(["continuationItemRenderer", "continuationItemViewModel"],
                 except: ["showEngagementPanelEndpoint", "engagementPanel"])
            .last?.value.all(["continuationCommand"])
            .compactMap { $0.value.first("token").string }.first
    }

    /// A channel's Home tab: titled shelves of videos, playlists and channels.
    /// - Parameter part: sets the names of later parts' rows apart.
    static func channelHome(_ response: JSON, part: String = "") -> FeedPage {
        let more = ["onResponseReceivedCommands", "onResponseReceivedActions", "onResponseReceivedEndpoints"]
            .flatMap { response[$0].array }
            .flatMap { $0["appendContinuationItemsAction"]["continuationItems"].array }
        let sections = (response["contents"].first("sectionListRenderer")["contents"].array + more)
            .flatMap { $0["itemSectionRenderer"].exists ? $0["itemSectionRenderer"]["contents"].array : [$0] }
        var items: [FeedItem] = []
        for (index, section) in sections.enumerated() {
            let shelf = section["shelfRenderer"]
            // Shelves can repeat a video, and rows need distinct names.
            var content = self.items(in: shelf.exists ? shelf["content"] : section)
                .map { FeedItem(id: "\(part)\(index)-\($0.id)", kind: $0.kind) }
            guard !content.isEmpty else { continue }
            if let title = shelf["title"].text {
                let id = shelf["endpoint"].first("browseId").string ?? ""
                // The rest are a tap away, in the playlist or the Videos tab.
                if !id.isEmpty, case .video = content[0].kind { content = Array(content.prefix(4)) }
                items.append(FeedItem(id: "\(part)\(index)", kind: .heading(
                    title, id.hasPrefix("VL") ? Playlist(id: String(id.dropFirst(2)), title: title) : nil)))
            }
            items += content
        }
        return FeedPage(
            items: items, continuation: sections.last { $0["continuationItemRenderer"].exists }.flatMap(continuation),
            header: channelHeader(response))
    }

    private static func items(in json: JSON) -> [FeedItem] {
        json.all(classic.union(playlistKeys).union(channelKeys).union(["lockupViewModel"]))
            .compactMap { key, value in
                if let video = key == "lockupViewModel" ? lockup(value) : classic.contains(key) ? video(value) : nil {
                    return FeedItem(id: video.id, kind: .video(video))
                }
                if let playlist = playlist(key, value) {
                    return FeedItem(id: playlist.id, kind: .playlist(playlist))
                }
                if channelKeys.contains(key), let channel = summary(value) {
                    return FeedItem(id: channel.id, kind: .channel(channel))
                }
                return nil
            }
    }

    static func playlists(_ response: JSON) -> [Playlist] {
        var seen = Set<String>()
        return response["contents"].all(playlistKeys.union(["lockupViewModel"]))
            .compactMap(playlist).filter { seen.insert($0.id).inserted }
    }

    private static func playlist(_ key: String, _ json: JSON) -> Playlist? {
        let found: Playlist
        if playlistKeys.contains(key) {
            guard let id = json["playlistId"].string, let title = json["title"].text else { return nil }
            found = Playlist(
                id: id, title: title,
                detail: json["videoCountText"].text ?? json["videoCountShortText"].text,
                thumbnail: image(json["thumbnail"]["thumbnails"].exists
                    ? json["thumbnail"]["thumbnails"] : json.first("thumbnails")))
        } else {
            guard json["contentType"].string == "LOCKUP_CONTENT_TYPE_PLAYLIST",
                  let id = json["contentId"].string,
                  let title = json["metadata"]["lockupMetadataViewModel"]["title"].text else { return nil }
            found = Playlist(
                id: id, title: title,
                detail: json["contentImage"].first("thumbnailBadgeViewModel")["text"].text,
                thumbnail: image(json["contentImage"].first("sources")))
        }
        // Mixes are endless and made up on the spot, so they cannot be opened.
        return found.id.hasPrefix("RD") ? nil : found
    }

    static func channels(_ response: JSON) -> [ChannelSummary] {
        var seen = Set<String>()
        return response.all(channelKeys).compactMap { summary($0.value) }
            .filter { seen.insert($0.id).inserted }
    }

    private static func summary(_ json: JSON) -> ChannelSummary? {
        let ids = [json["channelId"].string] + json.all(["browseId"]).map { $0.value.string }
        let label = json["accessibility"].first("label").string ?? json["thumbnail"].first("label").string
        guard let id = ids.compactMap({ $0 }).first(where: { $0.hasPrefix("UC") }),
              let name = json["title"].text ?? json["displayName"].text ?? json["formattedTitle"].text ?? label
        else { return nil }
        return ChannelSummary(
            channel: Channel(id: id, name: name), avatar: image(json["thumbnail"]["thumbnails"]),
            detail: json["videoCountText"].text ?? json["subscriberCountText"].text,
            hasNew: json["hasNewContent"].raw as? Bool
                ?? (json["presentationStyle"].string == "GUIDE_ENTRY_PRESENTATION_STYLE_NEW_CONTENT"))
    }

    private static func channelHeader(_ response: JSON) -> ChannelHeader? {
        let header = response["header"]["pageHeaderRenderer"]
        let details = response["metadata"]["channelMetadataRenderer"]
        guard let name = details["title"].string else { return nil }
        return ChannelHeader(
            name: name,
            avatar: image(header.first("avatarViewModel")["image"]["sources"])
                ?? image(details["avatar"]["thumbnails"]),
            banner: image(header.first("imageBannerViewModel")["image"]["sources"]),
            details: header.first("metadataRows").array
                .flatMap { $0["metadataParts"].array.compactMap { $0["text"].text } },
            isSubscribed: isSubscribed(header, in: response))
    }

    /// What orders the Videos tab: newest, popular and oldest, by position
    /// because their names depend on the language.
    private static func sorts(_ response: JSON) -> [String] {
        let grid = response["contents"].first("richGridRenderer")["header"]
        func tokens(_ key: String) -> [String] {
            grid.all([key]).compactMap { $0.value.first("continuationCommand")["token"].string }
        }
        // Channels with other filters have a menu. The rest have three buttons.
        let menu = tokens("listItemViewModel")
        let found = menu.isEmpty ? tokens("chipViewModel") + tokens("chipCloudChipRenderer") : menu
        return found.count == 3 ? found : []
    }

    /// Nil if YouTube did not say. The button itself holds a fixed "no" and
    /// "yes" for its two looks, so neither tells anything.
    private static func isSubscribed(_ scope: JSON, in response: JSON) -> Bool? {
        let key = scope.first("subscribeState")["key"].string
        let entity = response.all(["subscriptionStateEntity"]).first {
            guard let other = $0.value["key"].string, let key = key else { return false }
            return other == key || (channelID(in: key) != nil && channelID(in: other) == channelID(in: key))
        }?.value
        // A "no" can be left out.
        if let entity = entity { return entity["subscribed"].raw as? Bool ?? false }
        return scope.first("subscribeButtonRenderer")["subscribed"].raw as? Bool
    }

    /// The channel that an entity's key was made from.
    private static func channelID(in key: String) -> String? {
        var text = (key.removingPercentEncoding ?? key).filter { $0 != "=" }
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text) else { return nil }
        let decoded = String(decoding: data, as: UTF8.self)
        guard let start = decoded.range(of: "UC", options: .literal)?.lowerBound else { return nil }
        let id = decoded[start...].prefix(24)
        return id.count == 24 ? String(id) : nil
    }

    /// The bar says it after the name, in text meant for VoiceOver.
    private static func subscribers(_ section: JSON, name: String?, in response: JSON) -> String? {
        if let name = name, let label = section.first("channelBarHeaderViewModel")["titleAccessibilityText"].string,
           label.hasPrefix(name) {
            let count = label.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
            if !count.isEmpty { return count }
        }
        return response["engagementPanels"].first("videoDescriptionInfocardsSectionRenderer")["sectionSubtitle"].text
    }

    static func saveOptions(_ response: JSON) -> [SaveOption] {
        response.all(["playlistAddToOptionRenderer"]).compactMap { _, option in
            guard let id = option["playlistId"].string, let title = option["title"].text else { return nil }
            return SaveOption(id: id, title: title, isSaved: option["containsSelectedVideos"].string == "ALL")
        }
    }

    /// Names the building blocks of a page this could not read, so the reason
    /// can be found. Contains nothing personal.
    static func outline(_ response: JSON) -> String {
        var names = Set<String>()
        func walk(_ value: Any) {
            if let list = value as? [Any] { return list.forEach(walk) }
            for (key, child) in value as? [String: Any] ?? [:] {
                if key.hasSuffix("Renderer") || key.hasSuffix("ViewModel") { names.insert(key) }
                walk(child)
            }
        }
        for key in ["contents", "items", "onResponseReceivedActions"] {
            if let raw = response[key].raw { walk(raw) }
        }
        return names.sorted().joined(separator: ", ")
    }

    static func watch(_ response: JSON) -> WatchInfo {
        let contents = response["contents"]
        let section = contents.first("slimVideoMetadataSectionRenderer")
        let metadata = section.first("videoMetadataViewModel")
        let header = response["engagementPanels"].first("videoDescriptionHeaderRenderer")
        let name = header["channel"].text
        let channelID = section.all(["browseId"]).compactMap { $0.value.string }
            .first { $0.hasPrefix("UC") }
        let comments = response["engagementPanels"].array.map { $0["engagementPanelSectionListRenderer"] }
            .first { $0["panelIdentifier"].string == "engagement-panel-comments-section" } ?? JSON(nil)
        let initial = section.first("likeStatusEntity")
        let status = response["frameworkUpdates"].all(["likeStatusEntity"])
            .first { $0.value["key"].string == initial["key"].string }?.value ?? initial

        return WatchInfo(
            title: metadata["title"].text ?? header["title"].text,
            channel: channelID.flatMap { id in name.map { Channel(id: id, name: $0) } },
            avatar: image(section.first("avatarViewModel")["image"]["sources"]),
            subscribers: subscribers(section, name: name, in: response),
            details: [header["views"].text, header["publishDate"].text].compactMap { $0 },
            description: RichText(response["engagementPanels"].first("attributedDescriptionBodyText")),
            related: videos(in: contents),
            relatedToken: contents.all(["itemSectionRenderer", "secondaryResults"]).map(\.value)
                .last { !videos(in: $0).isEmpty }.flatMap(continuation),
            likes: header.first("factoidIfIndifferent").first("value").text
                ?? header.first("factoidIfLiked").first("value").text,
            likeStatus: status["likeStatus"].string.flatMap(LikeStatus.init) ?? .none,
            isSubscribed: isSubscribed(section, in: response),
            commentCount: comments["header"].first("contextualInfo").text,
            commentsToken: comments["content"].first("continuationCommand")["token"].string)
    }

    static func accounts(_ response: JSON) -> [Account] {
        response.all(["accountItem", "accountItemRenderer"]).compactMap { _, item in
            guard let name = item["accountName"].text else { return nil }
            return Account(
                name: name,
                handle: item["channelHandle"].text ?? item["accountByline"].text,
                avatar: image(item["accountPhoto"]["thumbnails"]),
                isSelected: item["isSelected"].raw as? Bool ?? false,
                switchPath: item["serviceEndpoint"].first("signinUrl").string)
        }
    }

    static func videos(in json: JSON) -> [Video] {
        var seen = Set<String>()
        return json.all(classic.union(["lockupViewModel"]))
            .compactMap { $0.key == "lockupViewModel" ? lockup($0.value) : video($0.value) }
            .filter { seen.insert($0.id).inserted }
    }

    private static func video(_ json: JSON) -> Video? {
        guard let id = json["videoId"].string,
              let title = json["headline"].text ?? json["title"].text
        else { return nil }
        let byline = json["shortBylineText"].exists ? json["shortBylineText"] : json["longBylineText"]
        let overlays = json["thumbnailOverlays"]
        return Video(
            id: id, title: title,
            channel: channel(byline, name: byline.text), channelName: byline.text,
            avatar: image(json.first("channelThumbnailWithLinkRenderer")["thumbnail"]["thumbnails"]),
            length: json["lengthText"].text,
            isLive: overlays.first("thumbnailOverlayTimeStatusRenderer")["style"].string == "LIVE",
            isUpcoming: overlays.first("thumbnailOverlayTimeStatusRenderer")["style"].string == "UPCOMING",
            details: [json["shortViewCountText"].text ?? json["viewCountText"].text,
                      json["publishedTimeText"].text].compactMap { $0 },
            progress: overlays.first("percentDurationWatched").double.map { $0 / 100 },
            resumeTime: json["navigationEndpoint"]["watchEndpoint"]["startTimeSeconds"].double)
    }

    /// The newer layout, which YouTube is moving feeds over to.
    private static func lockup(_ json: JSON) -> Video? {
        guard json["contentType"].string == "LOCKUP_CONTENT_TYPE_VIDEO",
              let id = json["contentId"].string
        else { return nil }
        let metadata = json["metadata"]["lockupMetadataViewModel"]
        guard let title = metadata["title"].text else { return nil }
        let rows = metadata["metadata"]["contentMetadataViewModel"]["metadataRows"].array
            .map { $0["metadataParts"].array.compactMap { part in
                // Next to an icon the text is a bare number, so use the label.
                part["leadingIcon"].exists ? part["accessibilityLabel"].string : part["text"].text
            } }
            .filter { !$0.isEmpty }
        // A channel's own page leaves out the channel row.
        let name = rows.count > 1 ? rows[0].first : nil
        let badge = json["contentImage"].first("thumbnailBadgeViewModel")
        let isLive = badge["badgeStyle"].string?.contains("LIVE") ?? false
        return Video(
            id: id, title: title,
            channel: channel(metadata, name: name), channelName: name,
            avatar: image(metadata["image"].first("sources")),
            length: isLive ? nil : badge["text"].text, isLive: isLive,
            details: rows.last ?? [],
            progress: json["contentImage"].first("startPercent").double.map { $0 / 100 },
            resumeTime: json["rendererContext"].first("watchEndpoint")["startTimeSeconds"].double)
    }

    private static func channel(_ json: JSON, name: String?) -> Channel? {
        guard let name = name,
              let id = json.all(["browseId"]).compactMap({ $0.value.string })
                .first(where: { $0.hasPrefix("UC") })
        else { return nil }
        return Channel(id: id, name: name)
    }

    static func image(_ sources: JSON) -> URL? {
        sources.array.last?["url"].string
            .map { $0.hasPrefix("//") ? "https:" + $0 : $0 }
            .flatMap(URL.init(string:))
    }
}
