import XCTest

/// Runs the Mac app against the real YouTube, signed out.
final class MacUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        app.launchArguments = ["-onlyH264"]
        app.launch()
    }

    func testWatching() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        capture("home")
        search.click()
        search.typeText("linus tech tips\r")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        sleep(4)
        capture("search results")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(window.minX, 0, "The window should fit on the screen")
        XCTAssertLessThanOrEqual(window.width, NSScreen.main?.frame.width ?? .infinity)

        search.click()
        search.typeKey("a", modifierFlags: .command)
        search.typeText("https://youtu.be/dQw4w9WgXcQ?t=20\r")
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 20))
        let comment = app.staticTexts.matching(identifier: "comment").firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 40), "Comments should show beside the video")
        let error = app.staticTexts["player-error"]
        let times = app.staticTexts["times"]
        // The controls hide while the mouse is still.
        for _ in 0..<20 where !error.exists && !times.exists {
            wake()
            if times.exists { break }
        }
        sleep(4)
        capture("watch")
        wake()
        capture("controls")
        wake()
        let shown = app.labels(of: "times").first // At once, before the controls hide again.
        print("PLAYBACK RESULT:", error.exists ? "refused: \(text(error))"
            : shown.map { "playing at \($0)" } ?? "no controls")
        if shown != nil { checkKeys(times) }

        app.typeKey("f", modifierFlags: [])
        sleep(5)
        XCTAssertFalse(app.descendants(matching: .any)["open-video"].exists, "F should fill the screen")
        capture("full screen")
        app.typeKey(.escape, modifierFlags: [])
        sleep(3)
        app.typeKey("[", modifierFlags: .command)
        sleep(2)
        capture("mini player")

        // Command-click opens another in the background; Command-W closes.
        XCUIElement.perform(withKeyModifiers: .command) { videos.element(boundBy: 0).click() }
        let open = app.descendants(matching: .any).matching(identifier: "open-video")
        let two = expectation(for: NSPredicate { _, _ in open.count >= 2 }, evaluatedWith: nil)
        wait(for: [two], timeout: 10)
        capture("two videos")
        app.typeKey("w", modifierFlags: .command)
        sleep(2)
        app.typeKey("t", modifierFlags: [.command, .shift])
        let reopened = Date()
        sleep(4)
        capture("reopened")
        // The controls hide again after 2.5 s, so look at once.
        var isPlaying = false
        for _ in 0..<20 where !isPlaying && !error.exists {
            wake()
            isPlaying = times.exists
        }
        print("READING reopened after", Int(Date().timeIntervalSince(reopened)), "s")
        XCTAssertTrue(isPlaying || error.exists, "A reopened video should play")
        capture("reopened and playing")
        app.typeKey(",", modifierFlags: .command)
        sleep(2)
        capture("settings")
    }

    /// A list must go on loading for as long as it is scrolled.
    func testScrolling() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.click()
        search.typeText("linus tech tips\r")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        let found = scroll("video", until: 60, atX: 0.7)
        capture("scrolled")
        print("READING scrolled past \(found) results")
        XCTAssertGreaterThanOrEqual(found, 60, "The list should go on")
    }

    /// The page's own header scrolls along with the videos.
    func testChannel() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.click()
        search.typeText("linus tech tips\r")
        let channel = app.buttons.matching(identifier: "channel").firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 40))
        channel.click()
        XCTAssertTrue(app.buttons["Subscribe"].firstMatch.waitForExistence(timeout: 20))
        sleep(4)
        capture("channel")
        let found = scroll("video", until: 60, atX: 0.7)
        capture("scrolled channel")
        print("READING scrolled past \(found) videos of a channel")
        XCTAssertGreaterThanOrEqual(found, 60, "The list should go on")
    }

    func testScrollingBesideVideo() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.click()
        search.typeText("rick astley never gonna give you up official\r")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        videos.firstMatch.click()
        let comment = app.staticTexts.matching(identifier: "comment").firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 40))
        capture("comments beside")
        let read = scroll("comment", until: 60, atX: 0.88)
        print("READING scrolled past \(read) comments")
        capture("scrolled comments beside")
        XCTAssertGreaterThanOrEqual(read, 60, "Comments should go on")

        app.radioButtons["Related"].click()
        sleep(1)
        capture("related beside")
        let related = scroll("related-video", until: 45, atX: 0.88)
        print("READING scrolled past \(related) related videos")
        capture("scrolled related beside")
        XCTAssertGreaterThanOrEqual(related, 45, "Related videos should go on")
    }

    /// Scrolls down until that many different items were seen or no more come.
    private func scroll(_ identifier: String, until goal: Int, atX x: CGFloat) -> Int {
        var seen = Set<String>()
        var idle = 0
        while seen.count < goal, idle < 8 {
            let before = seen.count
            seen.formUnion(app.labels(of: identifier))
            idle = seen.count == before ? idle + 1 : 0
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.6))
                .scroll(byDeltaX: 0, deltaY: -900)
            usleep(500_000)
        }
        return seen.count
    }

    func testPlaylist() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.click()
        search.typeText(PlaylistCheck.link + "\r")
        let check = PlaylistCheck(app: app, capture: capture, press: { $0.click() }, wake: wake) { [app] in
            app.typeKey("9", modifierFlags: [])
            for _ in 0..<2 { app.typeKey("l", modifierFlags: []) }
        }
        check.run(row: "playlist-video")
        XCTAssertTrue(app.radioButtons["Playlist"].exists, "The rest of the playlist should show beside the video")
    }

    func testSync() throws {
        app.terminate()
        try OtherDevice(name: "iPhone").check(app, capture: capture)
    }

    func testHandover() throws {
        app.terminate()
        try OtherDevice(name: "iPhone").checkHandover(app, capture: capture) {
            app.typeKey(" ", modifierFlags: [])
        }
    }

    private func checkKeys(_ times: XCUIElement) {
        app.typeKey(" ", modifierFlags: [])
        sleep(1)
        let paused = text(times)
        sleep(2)
        wake()
        XCTAssertEqual(text(times), paused, "Space should pause")
        app.typeKey("l", modifierFlags: [])
        sleep(1)
        print("READING keys: paused at", paused, "then L gives", text(times))
        capture("paused")
        app.typeKey("5", modifierFlags: [])
        sleep(2)
        wake()
        XCTAssertTrue(text(times).hasPrefix("01:4"), "5 should go halfway, not to \(text(times))")
        app.typeKey(" ", modifierFlags: [])
    }

    private func wake() {
        let place = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        place.hover()
        place.withOffset(CGVector(dx: 6, dy: 6)).hover()
    }

    private func text(_ element: XCUIElement) -> String {
        element.label.isEmpty ? element.value as? String ?? "" : element.label
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
