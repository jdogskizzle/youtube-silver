import XCTest
@testable import SilverCore

/// Channels, playlists, comments and links, from trimmed real responses.
final class PageTests: XCTestCase {
    private func fixture(_ name: String) throws -> JSON {
        let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "json")
        return try JSON(data: Data(contentsOf: XCTUnwrap(url)))
    }

    func testChannelVideos() throws {
        let page = Parser.feed(try fixture("channel"))
        let header = try XCTUnwrap(page.header)
        XCTAssertEqual(header.name, "Linus Tech Tips")
        XCTAssertEqual(header.details, ["@LinusTechTips", "17M subscribers", "8K videos"])
        XCTAssertNotNil(header.avatar)
        XCTAssertNotNil(header.banner)
        XCTAssertEqual(page.sorts.count, 3)
        XCTAssertEqual(Set(page.sorts).count, 3)
        XCTAssertEqual(page.videos.count, 2)
        XCTAssertFalse(page.sorts.contains(try XCTUnwrap(page.continuation)))
    }

    /// Channels without other filters list the orders as plain buttons.
    func testSortButtons() throws {
        let chips = ["new", "popular", "old"].map { token in
            ["chipViewModel": ["text": token, "tapCommand": ["innertubeCommand": [
                "continuationCommand": ["token": token]]]]]
        }
        let response = ["contents": ["richGridRenderer": [
            "header": ["chipBarViewModel": ["chips": chips]], "contents": []]]]
        let page = Parser.feed(try JSON(data: JSONSerialization.data(withJSONObject: response)))
        XCTAssertEqual(page.sorts, ["new", "popular", "old"])
    }

    func testChannelHome() throws {
        let page = Parser.channelHome(try fixture("channel-home"))
        XCTAssertNil(page.continuation)
        guard case .video(let featured) = page.items[0].kind else { return XCTFail("Featured video first") }
        XCTAssertEqual(featured.id, "IA9LlfQ9X-Q")
        XCTAssertEqual(Set(page.items.map(\.id)).count, page.items.count)
        var kinds = ""
        for item in page.items {
            switch item.kind {
            case .video: kinds += "v"
            case .playlist: kinds += "p"
            case .channel(let summary):
                kinds += "c"
                XCTAssertTrue(summary.id.hasPrefix("UC"))
                XCTAssertFalse(summary.channel.name.isEmpty)
            case .heading(let title, let playlist):
                kinds += "h"
                XCTAssertFalse(title.isEmpty)
                if let playlist = playlist { XCTAssertFalse(playlist.id.hasPrefix("VL")) }
            }
        }
        // Without the Shorts shelf, which has nothing this can show.
        XCTAssertEqual(kinds, "vhvvhcchpp")
    }

    func testPlaylist() throws {
        let page = Parser.feed(try fixture("playlist"))
        XCTAssertEqual(page.videos.count, 2)
        XCTAssertEqual(page.videos[0].title, "What is Proxmox?")
        XCTAssertNotNil(page.continuation)
        XCTAssertNil(page.header, "A playlist is not a channel")
    }

    func testSubscribed() throws {
        let file = try XCTUnwrap(try fixture("watch-actions").raw as? [String: Any])
        // The same channel under the button's key, under another for it, and another channel.
        let own = "EhhVQ3VBWEZrZ3N3MUw3eGFDZm5kNUpKT3cgMygB"
        func state(_ key: String, _ subscribed: Bool?) -> Bool? {
            var entity: [String: Any] = ["key": key]
            entity["subscribed"] = subscribed
            var response = file
            response["frameworkUpdates"] = ["entityBatchUpdate": ["mutations": [
                ["entityKey": key, "payload": ["subscriptionStateEntity": entity]],
            ]]]
            return Parser.watch(JSON(response)).isSubscribed
        }
        XCTAssertEqual(state(own, true), true)
        XCTAssertEqual(state(own, false), false)
        XCTAssertEqual(state(own, nil), false)
        let other = Data("\u{12}\u{18}UCuAXFkgsw1L7xaCfnd5JJOw 4".utf8).base64EncodedString()
        XCTAssertEqual(state(other.replacingOccurrences(of: "=", with: "%3D"), true), true)
        XCTAssertNil(state("EhhVQ1NNT1FlQkoyUkFudUZ1bmduUU94TGcgMygB", true))
    }

    func testWatchActions() throws {
        let info = Parser.watch(try fixture("watch-actions"))
        XCTAssertEqual(info.likes, "19M")
        XCTAssertEqual(info.likeStatus, .none)
        XCTAssertNil(info.isSubscribed, "The button alone does not say")
        XCTAssertEqual(info.subscribers, "4.57M subscribers")
        XCTAssertEqual(info.commentCount, "2.4M")
        let token = try XCTUnwrap(info.commentsToken)
        let newest = try XCTUnwrap(Parser.newestFirst(token, videoID: "dQw4w9WgXcQ"))
        XCTAssertNotEqual(token, newest)
        XCTAssertNil(Parser.newestFirst(token, videoID: "aaaaaaaaaaa"))
        XCTAssertNil(Parser.newestFirst("not a token", videoID: "dQw4w9WgXcQ"))

        let description = try XCTUnwrap(info.description)
        let text = description.text as NSString
        let marked = description.links.map { link -> (String, LinkTarget) in
            (text.substring(with: NSRange(location: link.start, length: link.length)), LinkTarget(link.url))
        }
        XCTAssertEqual(marked[0].0, "#RickAstleyNever")
        XCTAssertEqual(marked[0].1, .search("#rickastleynever"))
        XCTAssertEqual(marked[1].1, .web(URL(string: "https://linktr.ee/rickastleynever")!))
    }

    func testComments() throws {
        let page = Parser.comments(try fixture("comments"))
        XCTAssertEqual(page.comments.count, 2)
        let comment = page.comments[0]
        XCTAssertEqual(comment.author, "@GabrielsEpicLifeofGoals")
        XCTAssertTrue(comment.text.text.hasPrefix("They should turn off ads"))
        XCTAssertEqual(comment.likes, "73K")
        XCTAssertEqual(comment.replyCount, "460 replies")
        XCTAssertNotNil(comment.repliesToken)
        XCTAssertNotNil(page.continuation)
        XCTAssertNotEqual(page.continuation, comment.repliesToken)
        XCTAssertNil(page.postingToken, "Signed out")

        let replies = Parser.comments(try fixture("replies"))
        XCTAssertEqual(replies.comments.count, 2)
        XCTAssertNil(replies.comments[0].repliesToken)
        XCTAssertNotNil(replies.continuation)
    }

    func testNewerCommentLayout() throws {
        let page = Parser.comments(try JSON(data: Data(#"""
        {"onResponseReceivedEndpoints": [{"appendContinuationItemsAction": {"continuationItems": [
          {"commentThreadRenderer": {"commentViewModel": {"commentViewModel": {"commentKey": "k1"}},
            "replies": {"commentRepliesRenderer": {"contents": [{"continuationItemRenderer":
              {"continuationEndpoint": {"continuationCommand": {"token": "r"}}}}]}}}}]}}],
         "frameworkUpdates": {"entityBatchUpdate": {"mutations": [{"payload": {"commentEntityPayload": {
           "key": "k1", "properties": {"commentId": "c1", "content": {"content": "See 1:05",
             "commandRuns": [{"startIndex": 4, "length": 4, "onTap": {"innertubeCommand":
               {"watchEndpoint": {"videoId": "abc", "startTimeSeconds": 65}}}}]}, "publishedTime": "1 day ago"},
           "author": {"displayName": "@me", "channelId": "UC1", "isCreator": true},
           "toolbar": {"likeCountNotliked": "12", "replyCount": "1"}}}}]}}}
        """#.utf8)))
        let comment = try XCTUnwrap(page.comments.first)
        XCTAssertEqual(comment.repliesToken, "r")
        XCTAssertEqual(comment.replyCount, "1 reply")
        XCTAssertTrue(comment.isByCreator)
        XCTAssertEqual(LinkTarget(comment.text.links[0].url), .video("abc", time: 65))
    }

    func testSignedInLists() throws {
        // Written by hand from published descriptions, as these need an account.
        let subscriptions = try JSON(data: Data(#"""
        {"contents": {"channelListSubMenuRenderer": {"contents": [
          {"channelListSubMenuAvatarRenderer": {"hasNewContent": true,
            "thumbnail": {"thumbnails": [{"url": "//a/b"}]},
            "accessibility": {"accessibilityData": {"label": "Someone"}},
            "navigationEndpoint": {"browseEndpoint": {"browseId": "UC1"}}}}]}}}
        """#.utf8))
        let channel = try XCTUnwrap(Parser.channels(subscriptions).first)
        XCTAssertEqual(channel.channel, Channel(id: "UC1", name: "Someone"))
        XCTAssertTrue(channel.hasNew)
        XCTAssertEqual(channel.avatar?.absoluteString, "https://a/b")

        let options = Parser.saveOptions(try JSON(data: Data(#"""
        {"contents": [{"addToPlaylistRenderer": {"playlists": [
          {"playlistAddToOptionRenderer": {"playlistId": "WL", "title": {"simpleText": "Watch later"},
            "containsSelectedVideos": "ALL"}},
          {"playlistAddToOptionRenderer": {"playlistId": "PL1", "title": {"runs": [{"text": "Mine"}]},
            "containsSelectedVideos": "NONE"}}]}}]}
        """#.utf8)))
        XCTAssertEqual(options.map(\.id), ["WL", "PL1"])
        XCTAssertEqual(options.map(\.isSaved), [true, false])
    }

    func testLinks() {
        func target(_ text: String) -> LinkTarget { LinkTarget(URL(string: text)!) }
        XCTAssertEqual(target("https://youtu.be/abc?t=1m5s"), .video("abc", time: 65))
        XCTAssertEqual(target("https://www.youtube.com/watch?v=abc&t=43s"), .video("abc", time: 43))
        XCTAssertEqual(target("https://m.youtube.com/shorts/abc"), .video("abc", time: nil))
        XCTAssertEqual(target("https://youtube.com/playlist?list=PL1"), .playlist("PL1"))
        XCTAssertEqual(target("https://www.youtube.com/channel/UC1/videos"), .channel("UC1"))
        let handle = URL(string: "https://www.youtube.com/@Someone")!
        XCTAssertEqual(LinkTarget(handle), .lookUp(handle))
        XCTAssertEqual(target("https://www.youtube.com/redirect?event=x&q=https%3A%2F%2Fyoutu.be%2Fabc"),
                       .video("abc", time: nil))
        for other in ["https://www.youtube.com/redirect?q=javascript:alert(1)", "https://notyoutube.com/watch?v=a",
                      "https://www.youtube.com/watch", "https://example.com/watch?v=abc"] {
            XCTAssertEqual(target(other), .web(URL(string: other)!))
        }
        XCTAssertNil(LinkTarget.seconds("soon"))
    }

    func testShortCounts() {
        XCTAssertEqual([999, 1_000, 1_550, 19_610_910, 2_000_000_000].map(Votes.short),
                       ["999", "1K", "1.5K", "19M", "2B"])
    }

    func testDescribingALinkedVideo() {
        var list = TabList()
        list.open(Video(id: "a", title: ""))
        list.describe("a", title: "Found", channel: Channel(id: "UC1", name: "Someone"))
        XCTAssertEqual(list.current?.video.title, "Found")
        list.describe("a", title: "Other", channel: nil)
        XCTAssertEqual(list.current?.video.title, "Found")
    }
}
