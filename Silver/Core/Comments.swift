import Foundation

struct Comment: Identifiable, Equatable {
    let id: String
    let author: String
    var channelID: String?
    var avatar: URL?
    let text: RichText
    var age: String?
    var likes: String?
    var isByCreator = false
    var replyCount: String?
    /// Fetches the replies. Nil if there are none.
    var repliesToken: String?
}

struct CommentPage {
    var comments: [Comment]
    var continuation: String?
    /// Allows posting. Present only when signed in with comments turned on.
    var postingToken: String?
}

extension Parser {
    static func comments(_ response: JSON) -> CommentPage {
        // Newer responses keep each comment's content apart from the list.
        var entities: [String: JSON] = [:]
        for (_, entity) in response["frameworkUpdates"].all(["commentEntityPayload"]) {
            if let key = entity["key"].string { entities[key] = entity }
        }
        let items = (response["onResponseReceivedEndpoints"].array)
            .flatMap { command in
                command["reloadContinuationItemsCommand"]["continuationItems"].array
                    + command["appendContinuationItemsAction"]["continuationItems"].array
            }
        let comments = items.compactMap { item -> Comment? in
            let thread = item["commentThreadRenderer"]
            let source = thread.exists ? thread : item
            guard var comment = classic(source.first("commentRenderer"))
                ?? source.first("commentKey").string.flatMap({ entities[$0] }).flatMap(entity)
            else { return nil }
            comment.repliesToken = thread["replies"].first("continuationCommand")["token"].string
            return comment
        }
        return CommentPage(
            comments: comments,
            continuation: items.last?["continuationItemRenderer"]
                .first("continuationCommand")["token"].string,
            postingToken: response.first("createCommentEndpoint")["createCommentParams"].string)
    }

    private static func classic(_ json: JSON) -> Comment? {
        guard let id = json["commentId"].string, let text = RichText(json["contentText"]) else { return nil }
        return Comment(
            id: id, author: json["authorText"].text ?? "",
            channelID: json["authorEndpoint"].first("browseId").string,
            avatar: image(json["authorThumbnail"]["thumbnails"]),
            text: text, age: json["publishedTimeText"].text, likes: json["voteCount"].text,
            isByCreator: json["authorIsChannelOwner"].raw as? Bool ?? false,
            replyCount: json["repliesCount"].text)
    }

    private static func entity(_ json: JSON) -> Comment? {
        let properties = json["properties"], author = json["author"], toolbar = json["toolbar"]
        guard let id = properties["commentId"].string, let text = RichText(properties["content"])
        else { return nil }
        let replies = toolbar["replyCount"].text.flatMap { $0 == "0" ? nil : $0 }
        return Comment(
            id: id, author: author["displayName"].string ?? "",
            channelID: author["channelId"].string,
            avatar: author["avatarThumbnailUrl"].string.flatMap(URL.init(string:)),
            text: text, age: properties["publishedTime"].string,
            likes: toolbar["likeCountNotliked"].text?.trimmingCharacters(in: .whitespaces),
            isByCreator: author["isCreator"].raw as? Bool ?? false,
            replyCount: replies.map { $0 == "1" ? "1 reply" : "\($0) replies" })
    }

    /// The same request with newest comments first. YouTube's mobile site has
    /// no such menu, but its token holds the order right after the video's ID.
    static func newestFirst(_ token: String, videoID: String) -> String? {
        guard var data = base64(token) else { return nil }
        let marker = Data([0x22, UInt8(videoID.utf8.count)]) + Data(videoID.utf8) + Data([0x30, 0])
        guard let range = data.range(of: marker) else { return nil }
        data[data.index(before: range.upperBound)] = 1
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "%3D")
    }

    private static func base64(_ token: String) -> Data? {
        var text = (token.removingPercentEncoding ?? token)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            .replacingOccurrences(of: "=", with: "")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        return Data(base64Encoded: text)
    }
}
