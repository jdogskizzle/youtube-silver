import XCTest
@testable import SilverCore

final class TabTests: XCTestCase {
    private func video(_ id: String) -> Video { Video(id: id, title: id) }
    private func ids(_ list: TabList) -> [String] { list.tabs.map(\.video.id) }

    func testOpenUsesANewTabUnlessAlreadyOpen() {
        var list = TabList()
        list.open(video("a"))
        list.open(video("b"))
        XCTAssertEqual(ids(list), ["a", "b"])
        XCTAssertEqual(list.current?.video.id, "b")
        list.open(video("a"))
        XCTAssertEqual(ids(list), ["a", "b"])
        XCTAssertEqual(list.current?.video.id, "a")
    }

    func testReplaceAndAddDoNotSwitch() {
        var list = TabList()
        list.open(video("a"))
        list.setProgress(time: 30, duration: 100)
        list.add(video("b"))
        list.add(video("c"))
        XCTAssertEqual(ids(list), ["a", "c", "b"])
        XCTAssertEqual(list.current?.video.id, "a")
        XCTAssertEqual(list.current?.time, 30)
        list.replace(video("d"))
        XCTAssertEqual(ids(list), ["d", "c", "b"])
        XCTAssertEqual(list.current?.time, 0)
    }

    func testClosing() {
        var list = TabList()
        ["a", "b", "c"].reversed().forEach { id in list.add(video(id)) }
        list.select(list.tabs.last!.id)
        let last = list.current!.id
        list.close(list.tabs[0].id)
        XCTAssertEqual(list.currentID, last, "Closing another tab should not switch")
        list.close(last)
        XCTAssertNotNil(list.current)
        list.close(list.currentID!)
        XCTAssertNil(list.currentID)
        XCTAssertTrue(list.tabs.isEmpty)
    }

    func testResumeTime() {
        XCTAssertEqual(VideoTab(video: video("a"), time: 50, duration: 100).resumeTime, 50)
        XCTAssertEqual(VideoTab(video: video("a"), time: 95, duration: 100).resumeTime, 0)
    }

    func testSurvivesSaving() throws {
        var list = TabList()
        list.open(video("a"))
        list.setProgress(time: 5, duration: 9)
        XCTAssertEqual(try JSONDecoder().decode(TabList.self, from: JSONEncoder().encode(list)), list)
    }

    func testBestQuality() {
        let options = ["1080p60", "720p", "360p"].map { Quality(id: $0, label: $0) }
        XCTAssertEqual(Quality.best(for: 1080, in: options)?.id, "1080p60")
        XCTAssertEqual(Quality.best(for: 480, in: options)?.id, "360p")
        XCTAssertEqual(Quality.best(for: 144, in: options)?.id, "360p")
        XCTAssertNil(Quality.best(for: 720, in: []))
    }
}
