import XCTest
@testable import SilverCore

final class PlaylistTests: XCTestCase {
    private let playlist = Playlist(id: "PL1", title: "Mine")
    private func video(_ id: String) -> Video { Video(id: id, title: id) }
    private func queue(_ ids: String, more: String? = nil) -> PlaylistQueue {
        PlaylistQueue(playlist: playlist, videos: ids.map { video(String($0)) }, continuation: more)
    }

    func testOrder() {
        let queue = queue("abc")
        XCTAssertEqual(queue.next(after: "a")?.id, "b")
        XCTAssertEqual(queue.previous(before: "b")?.id, "a")
        XCTAssertNil(queue.next(after: "c"), "It should stop at the end")
        XCTAssertNil(queue.previous(before: "a"))
        XCTAssertNil(queue.next(after: "x"))
        XCTAssertEqual(queue.place(of: "b"), "2 of 3")
    }

    func testPassesOverVideosThatAreNotOut() {
        var queue = queue("abc")
        queue.videos[1].isUpcoming = true
        XCTAssertEqual(queue.next(after: "a")?.id, "c")
        XCTAssertEqual(queue.previous(before: "c")?.id, "a")
    }

    func testLoadsMoreOnlyWhenNeeded() {
        XCTAssertFalse(queue("abc", more: "t").needsMore(for: "a"))
        XCTAssertTrue(queue("abc", more: "t").needsMore(for: "c"))
        XCTAssertTrue(queue("abc", more: "t").needsMore(for: "x"))
        XCTAssertFalse(queue("abc").needsMore(for: "c"))
        XCTAssertEqual(queue("abc", more: "t").place(of: "c"), "3 of 3+")
    }

    func testTabsKeepTheirPlaylist() throws {
        var list = TabList()
        list.open(video("a"), in: playlist)
        list.open(video("z"))
        list.open(video("a"))
        XCTAssertEqual(list.current?.playlist, playlist, "Switching back should keep it")
        list.replace(video("b"), in: playlist)
        XCTAssertEqual(list.tabs.map(\.video.id), ["b", "z"])
        XCTAssertEqual(list.current?.playlist, playlist)
        XCTAssertEqual(try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(list)), list)
        list.replace(video("c"))
        XCTAssertNil(list.current?.playlist, "Another video in the tab leaves the playlist")
        list.open(video("z"), in: playlist)
        XCTAssertEqual(list.current?.playlist, playlist)
    }

    func testTabsFromBeforePlaylistsLoad() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","video":{"id":"a","title":"a","isLive":false,"details":[]},"time":5,"duration":9}"#
        XCTAssertNil(try JSONDecoder().decode(VideoTab.self, from: Data(old.utf8)).playlist)
    }

    func testLinksWithAPlaylist() {
        func target(_ url: String) -> LinkTarget { LinkTarget(URL(string: url)!) }
        XCTAssertEqual(target("https://www.youtube.com/watch?v=abc&list=PL1&index=2"),
                       .video("abc", time: nil, playlist: "PL1"))
        XCTAssertEqual(target("https://www.youtube.com/watch?v=abc&list=RDabc"), .video("abc", time: nil))
    }
}
