import Foundation

enum Parser {
    private static let classic: Set<String> = [
        "videoWithContextRenderer", "compactVideoRenderer", "videoRenderer",
    ]

    static func feed(_ response: JSON) -> FeedPage {
        // Headers and pop-up panels hold unrelated items, so skip them.
        let sections = ["contents", "onResponseReceivedCommands",
                        "onResponseReceivedActions", "onResponseReceivedEndpoints"]
            .map { response[$0] }
        return FeedPage(
            videos: sections.flatMap(videos),
            continuation: sections.flatMap { $0.all(["continuationItemRenderer"]) }
                .last?.value.first("continuationCommand")["token"].string)
    }

    static func watch(_ response: JSON) -> WatchInfo {
        let contents = response["contents"]
        let section = contents.first("slimVideoMetadataSectionRenderer")
        let metadata = section.first("videoMetadataViewModel")
        let header = response["engagementPanels"].first("videoDescriptionHeaderRenderer")
        let name = header["channel"].text
        let channelID = section.all(["browseId"]).compactMap { $0.value.string }
            .first { $0.hasPrefix("UC") }

        return WatchInfo(
            title: metadata["title"].text ?? header["title"].text,
            channel: channelID.flatMap { id in name.map { Channel(id: id, name: $0) } },
            avatar: image(section.first("avatarViewModel")["image"]["sources"]),
            details: [header["views"].text, header["publishDate"].text].compactMap { $0 },
            description: response["engagementPanels"].first("attributedDescriptionBodyText").text,
            related: videos(in: contents))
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
            progress: overlays.first("percentDurationWatched").double.map { $0 / 100 })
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
            progress: json["contentImage"].first("startPercent").double.map { $0 / 100 })
    }

    private static func channel(_ json: JSON, name: String?) -> Channel? {
        guard let name = name,
              let id = json.all(["browseId"]).compactMap({ $0.value.string })
                .first(where: { $0.hasPrefix("UC") })
        else { return nil }
        return Channel(id: id, name: name)
    }

    private static func image(_ sources: JSON) -> URL? {
        sources.array.last?["url"].string
            .map { $0.hasPrefix("//") ? "https:" + $0 : $0 }
            .flatMap(URL.init(string:))
    }
}
