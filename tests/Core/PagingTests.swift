import XCTest
@testable import SilverCore

final class PagingTests: XCTestCase {
    private func videos(_ ids: String...) -> [Video] { ids.map { Video(id: $0, title: $0) } }

    private func more(
        known: [Video], _ parts: [String: ([Video], String?)]
    ) async throws -> (items: [Video], continuation: String?) {
        try await Paging.more(after: "1", known: known) { try XCTUnwrap(parts[$0]) }
    }

    func testAddsOnlyNewItems() async throws {
        let result = try await more(known: videos("a", "b"), ["1": (videos("b", "c", "c", "d"), "2")])
        XCTAssertEqual(result.items.map(\.id), ["c", "d"])
        XCTAssertEqual(result.continuation, "2")
    }

    func testSkipsPartsWithNothingNew() async throws {
        let result = try await more(known: videos("a"), [
            "1": ([], "2"), "2": (videos("a"), "3"), "3": (videos("b"), "4")])
        XCTAssertEqual(result.items.map(\.id), ["b"])
        XCTAssertEqual(result.continuation, "4")
    }

    func testEnds() async throws {
        let last = try await more(known: [], ["1": ([], nil)])
        XCTAssertNil(last.continuation)
        // Never asks forever, even if YouTube keeps promising more.
        let endless = try await more(known: [], ["1": ([], "1")])
        XCTAssertTrue(endless.items.isEmpty)
        XCTAssertNil(endless.continuation)
    }

    func testPopUpPanelsDoNotEndTheList() throws {
        let page = Parser.feed(try JSON(data: Data(#"""
        {"contents": [
          {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "list"}}}},
          {"showEngagementPanelEndpoint": {"continuationItemRenderer":
            {"continuationEndpoint": {"continuationCommand": {"token": "panel"}}}}}]}
        """#.utf8)))
        XCTAssertEqual(page.continuation, "list")
    }

    func testChannelHomeGoesOn() throws {
        func item(_ id: String) -> String {
            #"{"itemSectionRenderer": {"contents": [{"videoWithContextRenderer": {"videoId": "\#(id)", "headline": {"simpleText": "x"}}}]}}"#
        }
        let next = #"{"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "t"}}}}"#
        let first = Parser.channelHome(try JSON(data: Data(
            #"{"contents": {"sectionListRenderer": {"contents": [\#(item("a")), \#(next)]}}}"#.utf8)))
        XCTAssertEqual(first.continuation, "t")
        let second = Parser.channelHome(try JSON(data: Data(
            #"{"onResponseReceivedActions": [{"appendContinuationItemsAction": {"continuationItems": [\#(item("a"))]}}]}"#
                .utf8)), part: "2")
        XCTAssertEqual(second.videos.map(\.id), ["a"])
        XCTAssertNil(second.continuation)
        XCTAssertNotEqual(first.items[0].id, second.items[0].id)
    }

    func testStartingPosition() {
        XCTAssertEqual(watchPage("a", at: 0).absoluteString, "https://m.youtube.com/watch?v=a")
        XCTAssertEqual(watchPage("a", at: 42.7).absoluteString, "https://m.youtube.com/watch?v=a&t=42s")

        let device = SyncDevice(id: "1", name: "Mac")
        var sync = TabSync(device: device)
        var video = Video(id: "a", title: "a", length: "10:00")
        XCTAssertEqual(sync.lastPosition(of: video), 0)
        video.progress = 0.5
        XCTAssertEqual(sync.lastPosition(of: video), 300)
        video.resumeTime = 312
        XCTAssertEqual(sync.lastPosition(of: video), 312)
        video.progress = 1
        video.resumeTime = nil
        XCTAssertEqual(sync.lastPosition(of: video), 0, "Finished videos start over")

        // A tab closed here further on counts for more than an older list.
        var list = TabList()
        list.open(video)
        list.setProgress(time: 400, duration: 600)
        sync.record(list, activity: .paused)
        list.closeAll()
        sync.record(list, activity: .idle)
        XCTAssertEqual(sync.lastPosition(of: video), 400)
    }
}
