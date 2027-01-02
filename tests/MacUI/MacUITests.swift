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
        wait(for: [two], timeout: 60)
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

    /// Fills the screen without a space of its own, and goes on playing.
    func testFullScreenInPlace() {
        app.terminate()
        // First, or macOS takes the number for a file to open and shows no window.
        app.launchArguments = ["-controlsSeconds", "60"] + app.launchArguments
        app.launch()
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        func choose(_ title: String) {
            app.typeKey(",", modifierFlags: .command)
            let picker = app.descendants(matching: .any)["full-screen-setting"]
            let isThere = picker.waitForExistence(timeout: 10)
            capture("settings \(title)")
            XCTAssertTrue(isThere)
            picker.click()
            app.menuItems[title].firstMatch.click()
            capture("setting \(title)")
            app.typeKey("w", modifierFlags: .command)
        }
        choose("In place")
        search.click()
        search.typeText("https://youtu.be/dQw4w9WgXcQ?t=20\r")
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 20))
        let count = expectation(for: NSPredicate(format: "label CONTAINS 'subscribers'"),
                                evaluatedWith: app.buttons["watch-channel"])
        wait(for: [count], timeout: 60)
        let error = app.staticTexts["player-error"], times = app.staticTexts["times"]
        for _ in 0..<20 where !error.exists && !times.exists { wake() }
        app.typeKey("1", modifierFlags: []) // Early on, as a slow machine can take minutes to get here.
        sleep(2)
        wake()
        let before = app.labels(of: "times").first

        app.typeKey("f", modifierFlags: [])
        sleep(1)
        capture("in place at once")
        let screen = NSScreen.main!.frame
        XCTAssertEqual(app.descendants(matching: .any)["Video"].firstMatch.frame.size, screen.size,
                       "The video should cover the whole screen")
        XCTAssertTrue(app.windows.firstMatch.exists, "VoiceOver should still find the window")
        sleep(6)
        wake()
        let during = app.labels(of: "times").first
        capture("in place")
        XCTAssertTrue(error.exists || showsPicture(), "The picture should fill the screen")
        app.typeKey(.escape, modifierFlags: [])
        sleep(3)
        wake()
        let after = app.labels(of: "times").first
        capture("back in the window")
        XCTAssertTrue(error.exists || showsPicture(), "The picture should show in the window again")
        capture("picture back in the window")
        print("READING times", before ?? "-", "|", during ?? "-", "|", after ?? "-", "| refused:", error.exists)
        XCTAssertLessThan(app.descendants(matching: .any)["Video"].firstMatch.frame.width, screen.width)
        XCTAssertTrue(search.exists && app.buttons["Back"].firstMatch.exists, "The toolbar should be back")
        app.typeKey("f", modifierFlags: [])
        sleep(2)
        app.typeKey("f", modifierFlags: [])
        sleep(3)
        capture("back a second time")
        XCTAssertTrue(search.exists && app.buttons["Back"].firstMatch.exists, "The toolbar should be back again")
        XCTAssertTrue(app.staticTexts["watch-title"].exists, "Escape should lead back to the video's page")
        if !error.exists {
            XCTAssertNotNil(during)
            XCTAssertNotEqual(before, during, "It should go on playing")
            XCTAssertNotEqual(during, after, "It should go on playing")
        }
        choose("In its own space")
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

    /// Whether the video's part of the screen has anything but black in it.
    private func showsPicture() -> Bool {
        for _ in 0..<5 {
            app.typeKey("3", modifierFlags: []) // Away from the dark end of the video.
            sleep(3)
            if isBright() { return true }
        }
        return false
    }

    private func isBright() -> Bool {
        let place = app.descendants(matching: .any)["Video"].firstMatch.frame
        let image = XCUIScreen.main.screenshot().image
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return false }
        let scale = CGFloat(bitmap.pixelsWide) / (NSScreen.main?.frame.width ?? 1)
        var bright = 0
        for x in 1..<20 {
            for y in 1..<10 { // Above the controls.
                let color = bitmap.colorAt(x: Int((place.minX + place.width * CGFloat(x) / 20) * scale),
                                           y: Int((place.minY + place.height * 0.6 * CGFloat(y) / 10) * scale))
                if (color?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0) > 0.2 { bright += 1 }
            }
        }
        print("READING picture:", bright, "of 171 bright, at", place)
        return bright > 20
    }

    private func wake() {
        let window = app.windows.firstMatch
        let place = (window.exists ? window : app.descendants(matching: .any)["Video"].firstMatch).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        place.hover()
        place.withOffset(CGVector(dx: 6, dy: 6)).hover()
    }

    private func text(_ element: XCUIElement) -> String {
        element.label.isEmpty ? element.value as? String ?? "" : element.label
    }

    private func capture(_ name: String) {
        let bitmap = NSBitmapImageRep(data: XCUIScreen.main.screenshot().image.tiffRepresentation!)!
        var rest = Substring(bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.4])!.base64EncodedString())
        while !rest.isEmpty { print("SHOT|\(name)|\(rest.prefix(3000))"); rest = rest.dropFirst(3000) }
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
