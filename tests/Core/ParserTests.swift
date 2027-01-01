import XCTest
@testable import SilverCore

/// The fixtures are trimmed copies of real, signed-out responses.
final class ParserTests: XCTestCase {
    private func fixture(_ name: String) throws -> JSON {
        let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "json")
        return try JSON(data: Data(contentsOf: XCTUnwrap(url)))
    }

    func testSearch() throws {
        let page = Parser.feed(try fixture("search"))
        XCTAssertEqual(page.videos.map(\.id), ["inmtIsvuLQ0", "sF80I-TQiW0", "rFZHOHl-L8A"])
        let video = page.videos[0]
        XCTAssertTrue(video.title.hasPrefix("cozy winter music"))
        XCTAssertEqual(video.channel, Channel(id: "UCSJ4gkVC6NrvII8umztf0Ow", name: "Lofi Girl"))
        XCTAssertEqual(video.length, "1:05:48")
        XCTAssertEqual(video.details, ["1M views", "2 weeks ago"])
        XCTAssertNotNil(video.avatar)
        XCTAssertNotNil(page.continuation)
    }

    func testContinuation() throws {
        let page = Parser.feed(try fixture("continuation"))
        XCTAssertEqual(page.videos.map(\.id), ["XbmvRfaufeE", "OO2kPK5-qno", "PlgncUNp-80"])
        XCTAssertNotNil(page.continuation)
    }

    func testNewerLockupLayout() throws {
        let page = Parser.feed(try fixture("lockup"))
        XCTAssertEqual(page.videos.map(\.id), ["kwTO7R6B5PE", "HIMLpeo_aKw", "ZKLHD-ddIOU"])
        let video = page.videos[0]
        XCTAssertEqual(video.title, "46 minutes of pure black screen")
        XCTAssertEqual(video.channel, Channel(id: "UCxT1rqSlGNTV_7kYXpE3bCA", name: "Mr. Black Screen"))
        XCTAssertEqual(video.length, "46:00")
        XCTAssertEqual(video.details, ["10 thousand views", "7y ago"])
        XCTAssertNotNil(video.avatar)
    }

    func testWatch() throws {
        let info = Parser.watch(try fixture("watch"))
        XCTAssertEqual(info.title, "Big Buck Bunny 60fps 4K - Official Blender Foundation Short Film")
        XCTAssertEqual(info.channel, Channel(id: "UCSMOQeBJ2RAnuFungnQOxLg", name: "Blender"))
        XCTAssertEqual(info.details, ["23,731,630 views", "Nov 10, 2014"])
        XCTAssertTrue(info.description?.text.hasPrefix("UHD High Frame rate") ?? false)
        XCTAssertEqual(info.related.map(\.id), ["Sief5j9d4zM", "26cQFILVMfw", "vE57fPUAQh0"])
        XCTAssertNotNil(info.avatar)
        XCTAssertNotNil(info.relatedToken)
    }

    /// Based on the format documented by YouTube.js, not a captured response.
    func testAccounts() {
        func item(_ name: String, selected: Bool) -> [String: Any] {
            ["accountItem": [
                "accountName": ["simpleText": name], "channelHandle": ["simpleText": "@\(name)"],
                "accountPhoto": ["thumbnails": [["url": "//yt3.ggpht.com/\(name)"]]],
                "isSelected": selected,
                "serviceEndpoint": ["selectActiveIdentityEndpoint": ["supportedTokens": [
                    ["accountStateToken": ["hasChannel": true]],
                    ["accountSigninToken": ["signinUrl": "/signin?authuser=\(name)"]],
                ]]],
            ]]
        }
        let accounts = Parser.accounts(JSON(["actions": [item("a", selected: true), item("b", selected: false)]]))
        XCTAssertEqual(accounts.map(\.name), ["a", "b"])
        XCTAssertEqual(accounts.map(\.isSelected), [true, false])
        XCTAssertEqual(accounts[1].handle, "@b")
        XCTAssertEqual(accounts[1].switchPath, "/signin?authuser=b")
        XCTAssertEqual(accounts[1].avatar?.absoluteString, "https://yt3.ggpht.com/b")
    }

    func testUnexpectedResponsesAreEmpty() {
        let page = Parser.feed(JSON(["contents": ["videoRenderer": ["videoId": 5]]]))
        XCTAssertTrue(page.videos.isEmpty)
        XCTAssertNil(page.continuation)
        XCTAssertTrue(Parser.watch(JSON(nil)).related.isEmpty)
    }
}
