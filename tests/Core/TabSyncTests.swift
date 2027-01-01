import XCTest
@testable import SilverCore

/// Stores tabs like iCloud: refuses to replace a version the writer never saw.
private final class FakeCloud {
    var tabs: [String: (tab: SyncedTab, version: Int)] = [:]
}

private struct Device {
    var list = TabList()
    var sync: TabSync
    var activity = TabSync.Activity.idle
    var seen: [String: Int] = [:]
    var closed: [String] = []
    var yields = 0

    init(_ name: String) { sync = TabSync(device: SyncDevice(id: name, name: name)) }

    mutating func record(_ now: Date) { sync.record(list, activity: activity, now: now) }

    mutating func exchange(_ cloud: FakeCloud, _ now: Date, isComplete: Bool = false) {
        fetch(cloud, now, isComplete: isComplete)
        for _ in 0..<5 where !sync.pending.isEmpty {
            var stored: [SyncedTab] = []
            for tab in sync.pending {
                let version = cloud.tabs[tab.id]?.version ?? 0
                guard version == seen[tab.id] ?? 0 else { continue }
                // Through JSON, as on the way to iCloud.
                let copy = try! JSONDecoder().decode(SyncedTab.self, from: JSONEncoder().encode(tab))
                XCTAssertEqual(copy, tab)
                cloud.tabs[tab.id] = (copy, version + 1)
                seen[tab.id] = version + 1
                stored.append(tab)
            }
            sync.saved(stored)
            if !sync.pending.isEmpty { fetch(cloud, now, isComplete: false) }
        }
        XCTAssertTrue(sync.pending.isEmpty)
    }

    mutating func fetch(_ cloud: FakeCloud, _ now: Date, isComplete: Bool) {
        let news = cloud.tabs.values.filter { isComplete || seen[$0.tab.id] != $0.version }
        for item in news { seen[item.tab.id] = item.version }
        let outcome = sync.receive(news.map(\.tab), isComplete: isComplete, list: list, activity: activity, now: now)
        list = outcome.list
        closed += outcome.closed.map(\.id)
        if outcome.yields { yields += 1; activity = .idle }
        // Saving what just arrived must not count as a change made here.
        let before = sync
        sync.record(list, activity: activity, now: now)
        if activity == .idle { XCTAssertEqual(before.unsaved, sync.unsaved) }
    }

    var ids: String { list.tabs.map(\.video.id).joined() }
    func time(_ id: String) -> Double? { list.tabs.first { $0.video.id == id }?.time }
}

final class TabSyncTests: XCTestCase {
    private var mac = Device("Mac")
    private var phone = Device("iPhone")
    private var cloud = FakeCloud()
    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        mac = Device("Mac")
        phone = Device("iPhone")
        cloud = FakeCloud()
    }

    private func video(_ id: String) -> Video { Video(id: id, title: "Title \(id)") }

    private func exchange(times: Int = 2) {
        for _ in 0..<times {
            mac.exchange(cloud, now)
            phone.exchange(cloud, now)
        }
        XCTAssertEqual(mac.ids, phone.ids)
        XCTAssertEqual(mac.sync.tabs, phone.sync.tabs)
    }

    private func open(_ ids: String, on device: inout Device) {
        for id in ids.map(String.init) { device.list.open(video(id)) }
        device.record(now)
    }

    func testFirstSyncKeepsEverythingOpenOnEither() {
        open("abc", on: &mac)
        open("cd", on: &phone)
        exchange()
        XCTAssertEqual(Set(mac.ids), Set("abcd"))
        XCTAssertEqual(mac.list.current?.video.id, "c", "What is current stays each device's own")
        XCTAssertEqual(phone.list.current?.video.id, "d")
        let writes = cloud.tabs.values.map(\.version).reduce(0, +)
        exchange(times: 3)
        XCTAssertEqual(cloud.tabs.values.map(\.version).reduce(0, +), writes, "Nothing more to store")
    }

    func testClosingAndReopening() {
        open("abc", on: &mac)
        exchange()
        now += 5
        phone.list.close(phone.list.tabs[1].id)
        phone.record(now)
        exchange()
        XCTAssertEqual(mac.ids, "ac")
        XCTAssertEqual(mac.closed, ["b"])
        XCTAssertEqual(mac.sync.recentlyClosed.first?.openDevice.name, "iPhone")

        now += 5
        let back = mac.sync.recentlyClosed[0]
        mac.list.restore(VideoTab(video: back.video), at: mac.sync.place(of: "b", in: mac.list))
        mac.record(now)
        exchange()
        XCTAssertEqual(phone.ids, "abc")
    }

    func testMovingStoresOnlyWhatMoved() {
        open("abcdef", on: &mac)
        exchange()
        now += 5
        mac.list.move(from: [5], to: 1)
        mac.record(now)
        XCTAssertEqual(mac.sync.unsaved, ["f"])
        exchange()
        XCTAssertEqual(phone.ids, "afbcde")
    }

    func testMovesAndClosesAtTheSameTimeSettle() {
        open("abcdef", on: &mac)
        exchange()
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            now += 1
            for keyPath in [\TabSyncTests.mac, \TabSyncTests.phone] {
                let count = self[keyPath: keyPath].list.tabs.count
                switch Int.random(in: 0..<4, using: &random) {
                case 0 where count > 1:
                    self[keyPath: keyPath].list.move(from: [Int.random(in: 0..<count)], to: Int.random(in: 0...count))
                case 1 where count > 2: self[keyPath: keyPath].list.close(self[keyPath: keyPath].list.tabs[0].id)
                default: self[keyPath: keyPath].list.open(video(String("abcdefghij".randomElement()!)))
                }
                self[keyPath: keyPath].record(now)
            }
            exchange(times: 3)
        }
    }

    func testContinuingOnTheOtherDevice() {
        open("ab", on: &mac)
        mac.activity = .playing(rate: 1)
        mac.list.setProgress(time: 100, duration: 600)
        mac.record(now)
        exchange()
        now += 6
        let playing = phone.sync.playingElsewhere(at: now)
        XCTAssertEqual(playing?.id, "b")
        XCTAssertEqual(playing?.watch.position(at: now) ?? 0, 106, accuracy: 0.01)
        XCTAssertNil(mac.sync.playingElsewhere(at: now))

        // The Mac plays on while the phone gets ready.
        phone.list.select(phone.list.tabs[1].id)
        phone.list.setProgress(time: 106, duration: 600)
        phone.activity = .starting
        phone.record(now)
        exchange()
        XCTAssertEqual(mac.yields, 0)
        XCTAssertEqual(phone.yields, 0)

        now += 2
        phone.activity = .playing(rate: 1)
        phone.record(now)
        // A late report from the Mac does not take it back.
        now += 1
        mac.list.setProgress(time: 140, duration: 600)
        mac.record(now)
        exchange()
        XCTAssertEqual(mac.yields, 1)
        XCTAssertEqual(phone.yields, 0)
        XCTAssertEqual(mac.time("b"), 106)

        // And back again.
        now += 60
        phone.list.setProgress(time: 166, duration: 600)
        phone.record(now)
        exchange()
        XCTAssertEqual(mac.time("b"), 166)
        mac.activity = .playing(rate: 1)
        mac.record(now)
        exchange()
        XCTAssertEqual(phone.yields, 1)
    }

    func testAnIdleDeviceLeavesThePositionAlone() {
        open("ab", on: &mac)
        exchange()
        now += 5
        phone.activity = .playing(rate: 1)
        phone.list.select(phone.list.tabs[1].id)
        phone.list.setProgress(time: 200, duration: 600)
        phone.record(now)
        exchange()
        now += 5
        mac.list.setProgress(time: 0, duration: 600)
        mac.record(now)
        exchange()
        XCTAssertEqual(phone.yields, 0)
        XCTAssertEqual(phone.time("b"), 200)
    }

    func testPlayingIsReportedSparingly() {
        open("a", on: &mac)
        mac.activity = .playing(rate: 2)
        mac.record(now)
        exchange()
        var reports = 0
        for second in 1...60 {
            now += 1
            mac.list.setProgress(time: Double(second * 2), duration: 600)
            mac.record(now)
            reports += mac.sync.pending.count
            mac.exchange(cloud, now)
        }
        XCTAssertEqual(reports, 6)
        mac.list.setProgress(time: 400, duration: 600)
        mac.record(now)
        XCTAssertEqual(mac.sync.pending.count, 1, "A jump is reported at once")
        now += 40
        XCTAssertNil(phone.sync.playingElsewhere(at: now), "It may have crashed or gone offline")
    }

    func testClosingElsewhereSparesWhatIsPlaying() {
        open("ab", on: &mac)
        mac.activity = .playing(rate: 1)
        mac.record(now)
        exchange()
        now += 5
        phone.list.closeAll()
        phone.record(now)
        exchange()
        XCTAssertEqual(mac.ids, "b")
        XCTAssertEqual(phone.ids, "b")
    }

    func testPositionsFromBeforeSyncingLose() {
        open("a", on: &mac)
        now += 5
        mac.list.setProgress(time: 300, duration: 600)
        mac.record(now)
        mac.exchange(cloud, now)
        now += 100
        phone.list.open(video("a"))
        phone.list.setProgress(time: 20, duration: 600)
        phone.record(now)
        exchange()
        XCTAssertEqual(phone.time("a"), 300)
        XCTAssertEqual(mac.time("a"), 300)
    }

    func testOfflineChangesMerge() {
        open("abc", on: &mac)
        exchange()
        now += 10
        mac.list.close(mac.list.tabs[0].id)
        mac.record(now)
        phone.list.open(video("d"))
        phone.list.setProgress(time: 50, duration: 100)
        phone.record(now)
        exchange()
        XCTAssertEqual(Set(mac.ids), Set("bcd"))
        XCTAssertEqual(mac.time("d"), 50)
    }

    func testOldClosedTabsAreCleared() {
        open("ab", on: &mac)
        exchange()
        now += 5
        var tablet = phone
        mac.list.close(mac.list.tabs[0].id)
        mac.record(now)
        exchange()
        // Another device last seen before the close.
        now += TabSync.keepsClosed + 60
        XCTAssertEqual(mac.sync.clearOld(now: now), ["a"])
        cloud.tabs["a"] = nil
        XCTAssertEqual(mac.sync.recentlyClosed, [])
        tablet.exchange(cloud, now, isComplete: true)
        XCTAssertNil(cloud.tabs["a"], "It should not come back")
        XCTAssertEqual(tablet.ids, "b")
    }

    func testAnEmptiedCloudIsFilledAgain() {
        open("ab", on: &mac)
        exchange()
        cloud.tabs = [:]
        mac.seen = [:]
        now += 60
        mac.exchange(cloud, now, isComplete: true)
        XCTAssertEqual(Set(cloud.tabs.keys), ["a", "b"])
        XCTAssertEqual(mac.ids, "ab")
    }

    func testPlaylistsGoOnOnBoth() {
        let playlist = Playlist(id: "PL1", title: "Mine")
        mac.list.open(video("a"), in: playlist)
        mac.list.add(video("z"))
        mac.record(now)
        exchange()
        phone.list.select(phone.list.tabs.first { $0.video.id == "a" }!.id)
        XCTAssertEqual(phone.list.current?.playlist, playlist)
        now += 100
        mac.list.replace(video("b"), in: playlist)
        mac.record(now)
        exchange()
        XCTAssertEqual(phone.ids, "bz")
        XCTAssertEqual(phone.list.current?.video.id, "b", "It should follow the playlist")
        XCTAssertEqual(phone.list.current?.playlist, playlist)
        XCTAssertEqual(phone.closed, [], "Going on is not closing")
    }

    func testOlderVersionsDoNotLoseThePlaylist() {
        mac.list.open(video("a"), in: Playlist(id: "PL1", title: "Mine"))
        mac.record(now)
        let mine = mac.sync.tabs["a"]!
        var old = mine
        old.playlist = nil
        XCTAssertEqual(mine.merged(with: old).playlist?.id, "PL1")
        XCTAssertEqual(old.merged(with: mine).playlist?.id, "PL1")
    }
}
