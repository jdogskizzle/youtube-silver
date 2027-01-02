import XCTest

/// Runs the app against the real YouTube, SponsorBlock and DeArrow, signed out.
final class SilverUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launch()
    }

    func testSync() throws {
        app.terminate()
        try OtherDevice(name: "Mac").check(app, capture: capture)
    }

    func testHandover() throws {
        app.terminate()
        try OtherDevice(name: "Mac").checkHandover(app, capture: capture) {
            let button = app.buttons.matching(NSPredicate(format: "label IN {'Play', 'Pause'}")).firstMatch
            if !button.exists {
                app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
                _ = button.waitForExistence(timeout: 2)
            }
            touch(button)
        }
    }

    func testPlaylist() {
        app.terminate()
        app.launchArguments += ["-controlsSeconds", "60"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Search"].waitForExistence(timeout: 40))
        search(PlaylistCheck.link)
        func wake() {
            if !app.sliders["Position"].exists, !app.staticTexts["player-error"].exists {
                app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
                sleep(1)
            }
        }
        let check = PlaylistCheck(app: app, capture: capture, press: touch, wake: wake) { [app] in
            app.sliders["Position"].coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        }
        check.run(row: "video")
        let bar = app.buttons["queue"].firstMatch
        XCTAssertTrue(bar.exists, "What comes next should show under the video")
        touch(bar)
        let isOpen = app.buttons["Close playlist"].waitForExistence(timeout: 20)
        capture("whole playlist")
        XCTAssertTrue(isOpen, "The whole playlist should open")
    }

    /// Needs nothing to play, so it also works where YouTube refuses.
    func testWholePlaylist() {
        XCTAssertTrue(app.tabBars.buttons["Search"].waitForExistence(timeout: 40))
        search(PlaylistCheck.link)
        let rows = app.buttons.matching(identifier: "video")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 40))
        touch(rows.firstMatch)
        let bar = app.buttons["queue"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 40), "What comes next should show under the video")
        touch(bar)
        let close = app.buttons["Close playlist"]
        XCTAssertTrue(close.waitForExistence(timeout: 20), "The whole playlist should open")
        let second = app.descendants(matching: .any).matching(identifier: "playlist-video").element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        touch(second)
        sleep(6)
        XCTAssertTrue(close.exists, "The playlist should stay open when the video changes")
        capture("playlist after choosing")
        touch(close)
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        capture("second video")
        XCTAssertNotEqual(app.staticTexts["watch-title"].label, "Rick Astley - Never Gonna Give You Up (Official Music Video)")
    }

    func testWatchingAndTabs() {
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 40), "Home should offer sign-in")
        search("rick astley never gonna give you up official")

        // The title DeArrow's community chose, in the default title case.
        let video = app.buttons.matching(NSPredicate(
            format: "identifier == 'video' AND label ==[c] %@",
            "Rick Astley - Never Gonna Give You Up (Official Music Video)")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 40), "DeArrow should replace the title")
        capture("search")
        touch(video)
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 10))

        // YouTube refuses playback to many build servers, so either outcome is
        // accepted. The log records which one happened.
        let error = app.staticTexts["player-error"]
        let position = app.sliders["Position"]
        let settled = expectation(for: NSPredicate { _, _ in error.exists || position.exists },
                                  evaluatedWith: nil)
        wait(for: [settled], timeout: 45)
        print("PLAYBACK RESULT:", error.exists ? "refused: \(error.label)" : "playing")
        if position.exists {
            checkPlayback()
            checkBackground()
        }
        capture("watch")

        // Full screen must cover the whole display, home bar included.
        XCUIDevice.shared.orientation = .landscapeLeft
        let web = app.webViews.firstMatch
        let filled = expectation(for: NSPredicate { [app] _, _ in
            let window = app.windows.firstMatch.frame
            return window.width > window.height && abs(web.frame.maxY - window.maxY) < 1
                && abs(web.frame.minY - window.minY) < 1 && abs(web.frame.width - window.width) < 1
        }, evaluatedWith: nil)
        wait(for: [filled], timeout: 10)
        sleep(5) // Long enough for the controls to hide.
        capture("full screen")
        XCUIDevice.shared.orientation = .portrait

        // Another video opens in its own tab, listed along the bottom.
        let strip = app.buttons.matching(identifier: "strip-tab")
        XCTAssertTrue(strip.firstMatch.waitForExistence(timeout: 10))
        app.buttons["Browse videos"].tap()
        XCTAssertTrue(app.buttons["Close tab"].waitForExistence(timeout: 5))
        touch(app.buttons.matching(identifier: "video").element(boundBy: 1))
        XCTAssertTrue(strip.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(strip.count, 2)
        capture("tab strip")
        strip.element(boundBy: 0).tap()

        app.buttons["Browse videos"].tap()
        app.buttons["More"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Play in current tab"].waitForExistence(timeout: 5))
        capture("menu")
        app.buttons["Play in current tab"].tap()
        XCTAssertTrue(strip.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(strip.count, 2)

        printDiagnostics()

        // Tabs survive a restart without starting to play.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Tabs"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons["Tabs"].value as? String, "2")
        app.buttons["Close tab"].tap()
        XCTAssertEqual(app.buttons["Tabs"].value as? String, "1")
        app.buttons["Close tab"].tap()
        XCTAssertFalse(app.buttons["Close tab"].isHittable)
    }

    /// Finds a sponsored video and jumps to its segment, which must be skipped.
    func testSegments() {
        search("linus tech tips")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        let list = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Segments ('")).firstMatch
        for _ in 0..<6 {
            touch(inView(videos))
            XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 10))
            if list.waitForExistence(timeout: 6) { break }
            app.buttons["Browse videos"].tap()
            _ = videos.firstMatch.waitForExistence(timeout: 5)
            app.swipeUp()
        }
        XCTAssertTrue(list.exists, "None of the videos had a segment")
        let position = app.sliders["Position"]
        let error = app.staticTexts["player-error"]
        let settled = expectation(for: NSPredicate { _, _ in error.exists || position.exists }, evaluatedWith: nil)
        wait(for: [settled], timeout: 45)
        capture("segments")
        if error.exists { return print("PLAYBACK RESULT: refused: \(error.label)") }

        sleep(3)
        touch(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sponsor'")).firstMatch)
        XCTAssertTrue(app.buttons["Unskip"].waitForExistence(timeout: 10), "The sponsor should be skipped")
        capture("skipped")
    }

    /// Lists must go on loading for as long as they are scrolled.
    func testScrolling() {
        search("linus tech tips")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        let found = scroll("video", until: 60)
        print("READING scrolled past \(found) results")
        capture("scrolled search")
        XCTAssertGreaterThanOrEqual(found, 60, "Search should go on")
    }

    func testScrollingBelowVideo() {
        search("rick astley never gonna give you up official")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        touch(videos.firstMatch)
        let comments = app.buttons["comments"]
        XCTAssertTrue(comments.waitForExistence(timeout: 20))
        touch(comments)
        let comment = app.staticTexts.matching(identifier: "comment")
        XCTAssertTrue(comment.firstMatch.waitForExistence(timeout: 20))
        let read = scroll("comment", until: 45)
        print("READING scrolled past \(read) comments")
        capture("scrolled comments")
        XCTAssertGreaterThanOrEqual(read, 45, "Comments should go on")

        app.buttons["Close comments"].tap()
        sleep(2)
        let related = scroll("video", until: 45)
        print("READING scrolled past \(related) related videos")
        capture("scrolled related")
        XCTAssertGreaterThanOrEqual(related, 45, "Related videos should go on")
    }

    /// Scrolls down until that many different items were seen or no more come.
    private func scroll(_ identifier: String, until goal: Int) -> Int {
        var seen = Set<String>()
        var idle = 0
        while seen.count < goal, idle < 8 {
            let before = seen.count
            seen.formUnion(app.labels(of: identifier))
            idle = seen.count == before ? idle + 1 : 0
            app.swipeUp()
        }
        return seen.count
    }

    /// Opens a channel, its sorting and Home tab, then comments and a link.
    func testPages() {
        search("linus tech tips")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        capture("search results")
        touch(app.buttons.matching(identifier: "channel").firstMatch)
        XCTAssertTrue(app.buttons["Most viewed"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Subscribe"].exists)
        capture("channel")
        let newest = videos.firstMatch.label
        app.buttons["Oldest"].tap()
        let changed = expectation(for: NSPredicate { _, _ in
            videos.firstMatch.exists && videos.firstMatch.label != newest
        }, evaluatedWith: nil)
        wait(for: [changed], timeout: 20)
        capture("oldest")
        app.segmentedControls.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["Videos"].waitForExistence(timeout: 20))
        capture("channel home")
        let all = app.buttons["See all"].firstMatch
        for _ in 0..<8 where !(all.exists && all.isHittable) { app.swipeUp() }
        all.tap()
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 20))
        capture("playlist")

        touch(videos.firstMatch)
        let comments = app.buttons["comments"]
        XCTAssertTrue(comments.waitForExistence(timeout: 20))
        sleep(2)
        capture("watch actions")
        print("READING likes:", app.buttons["Like"].value ?? "", "dislikes:", app.buttons["Dislike"].value ?? "")
        touch(comments)
        let comment = app.staticTexts.matching(identifier: "comment").firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 20))
        capture("comments")
        app.buttons.matching(NSPredicate(format: "label ENDSWITH 'replies' OR label ENDSWITH 'reply'")).firstMatch.tap()
        sleep(3)
        capture("replies")
        app.buttons["Close comments"].tap()
        app.buttons["watch-channel"].tap()
        sleep(4)
        capture("channel from video")
        XCTAssertTrue(app.buttons["Most viewed"].waitForExistence(timeout: 20))

        // Liking needs an account.
        touch(videos.firstMatch)
        XCTAssertTrue(app.buttons["Like"].waitForExistence(timeout: 20))
        sleep(2)
        app.buttons["Like"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 10) || app.buttons["Done"].exists)
        capture("sign in")
    }

    /// Links in a description must open inside the app.
    func testLinks() {
        search("rick astley never gonna give you up official")
        let video = app.buttons.matching(identifier: "video").firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 40))
        touch(video)
        let more = app.buttons["Show more"]
        XCTAssertTrue(more.waitForExistence(timeout: 20))
        more.tap()
        let tag = app.links["#RickAstleyNever"]
        XCTAssertTrue(tag.waitForExistence(timeout: 5))
        capture("description")
        tag.tap()
        XCTAssertTrue(app.navigationBars["#rickastleynever"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(identifier: "video").firstMatch.waitForExistence(timeout: 20))
        capture("hashtag")
        for tab in ["Subscriptions", "Library"] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 5))
            capture(tab)
        }
    }

    func testSettings() {
        let account = app.buttons["Account and settings"].firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 20))
        account.tap()

        app.buttons["Playback and captions"].tap()
        XCTAssertTrue(app.switches["Captions on"].waitForExistence(timeout: 5))
        let resolution = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS '1080p' OR value CONTAINS '1080p'")).firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 3))
        capture("playback settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["DeArrow"].tap()
        XCTAssertTrue(app.switches["Replace titles"].waitForExistence(timeout: 5))
        capture("dearrow settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["SponsorBlock"].tap()
        XCTAssertTrue(app.switches["Use SponsorBlock"].waitForExistence(timeout: 5))
        capture("sponsorblock settings")
        let intro = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Intermission'")).firstMatch
        for _ in 0..<4 where !intro.isHittable { app.swipeUp() }
        intro.tap()
        app.descendants(matching: .any)["Auto skip"].firstMatch.tap()
        capture("category settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH 'Intermission' AND label CONTAINS 'Auto skip'"))
            .firstMatch.waitForExistence(timeout: 5))
    }

    /// Swipes in and out of full screen, and double taps to skip.
    func testGestures() {
        search("rick astley never gonna give you up official")
        let video = app.buttons.matching(identifier: "video").firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 40))
        touch(video)
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 10))
        let error = app.staticTexts["player-error"]
        let position = app.sliders["Position"]
        for _ in 0..<45 where !error.exists && !position.exists { sleep(1) }
        let picture = app.webViews.firstMatch
        let isWide = { [app] in app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }

        if position.exists {
            sleep(4) // The controls hide.
            let side = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            side.doubleTap()
            capture("skipped forward")
            picture.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).doubleTap()
            capture("skipped back")
            sleep(1)
            XCTAssertFalse(app.buttons["Pause"].exists, "Double taps should leave the controls hidden")
            func time() -> Double {
                let pause = app.buttons["Pause"]
                if !pause.exists { picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap() }
                _ = pause.waitForExistence(timeout: 2)
                let label = app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' / '")).firstMatch.label
                return label.split(separator: " ").first.map {
                    $0.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
                } ?? 0
            }
            let before = time()
            let start = Date()
            side.doubleTap()
            sleep(1)
            let moved = time() - before - Date().timeIntervalSince(start)
            print("READING skip moved", moved)
            XCTAssertEqual(moved, 10, accuracy: 3)
        } else {
            print("READING skip untested:", error.label)
        }

        func swipe(from: CGFloat, to: CGFloat) {
            picture.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: from))
                .press(forDuration: 0.05, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: to)))
            sleep(3)
        }
        swipe(from: 0.7, to: 0.1)
        XCTAssertTrue(isWide(), "Swiping up should fill the screen")
        capture("swiped up")
        swipe(from: 0.25, to: 0.75)
        XCTAssertFalse(isWide(), "Swiping down should leave full screen")
        XCTAssertTrue(app.staticTexts["watch-title"].exists)
        capture("swiped down")
        swipe(from: 0.2, to: 1.2)
        XCTAssertFalse(app.staticTexts["watch-title"].exists, "Swiping down again should shrink the player")
    }

    /// Only reports, because YouTube decides what a build server gets.
    private func checkPlayback() {
        let captions = app.buttons["Captions"]
        sleep(8)
        // Controls hide while playing, so pause to keep them on screen.
        let picture = app.webViews.firstMatch
        for _ in 0..<4 where !app.buttons["Play"].exists {
            if !app.buttons["Pause"].exists {
                picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
            }
            if app.buttons["Pause"].waitForExistence(timeout: 1) {
                picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
        }
        guard app.buttons["Play"].exists else { return print("READING could not pause") }
        capture("paused")
        touch(app.buttons["Quality"])
        print("READING qualities:", app.buttons.allElementsBoundByIndex.map(\.label).filter { $0.contains("p") && $0.first?.isNumber == true })
        capture("qualities")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        touch(captions)
        let english = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'English'")).firstMatch
        guard english.waitForExistence(timeout: 5) else { return print("READING no English captions") }
        english.tap()
        touch(app.buttons["Play"])
        sleep(12)
        let shown = app.webViews.firstMatch.staticTexts.allElementsBoundByIndex.prefix(8).map(\.label)
        print("READING caption text on page:", shown)
        capture("captions")
    }

    /// A playing video must carry on after the app is closed.
    private func checkBackground() {
        let position = app.sliders["Position"]
        func seconds() -> String {
            for _ in 0..<3 where !position.exists {
                app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
                _ = position.waitForExistence(timeout: 1)
            }
            return app.staticTexts.matching(NSPredicate(format: "label CONTAINS ' / '")).firstMatch.label
        }
        let before = seconds()
        XCUIDevice.shared.press(.home)
        sleep(15)
        app.activate()
        print("READING background playback:", before, "then 15 s away, then", seconds())
    }

    private func printDiagnostics() {
        app.buttons["Browse videos"].tap()
        app.buttons["Cancel"].tap()
        app.tabBars.buttons["Home"].tap()
        app.buttons["Account and settings"].firstMatch.tap()
        let diagnostics = app.buttons["Diagnostics"]
        for _ in 0..<3 where !diagnostics.isHittable { app.swipeUp() }
        diagnostics.tap()
        XCTAssertTrue(app.switches["Block ads"].waitForExistence(timeout: 5))
        for _ in 0..<3 {
            for line in app.debugDescription.split(separator: "\n") where line.contains("StaticText") {
                if let label = line.range(of: "label: ") { print("READING", line[label.upperBound...]) }
            }
            app.swipeUp()
        }
        app.buttons["Done"].tap()
    }

    private func search(_ text: String) {
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(text + "\n")
    }

    /// Touches the spot itself. XCTest's own check for whether an element can be
    /// tapped is unreliable for controls drawn over the web view.
    /// One with its middle well on screen, as the first may be half scrolled away.
    private func inView(_ elements: XCUIElementQuery) -> XCUIElement {
        let middle = app.windows.firstMatch.frame.insetBy(dx: 0, dy: 200)
        return elements.allElementsBoundByIndex.first {
            middle.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
        } ?? elements.firstMatch
    }

    private func touch(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func capture(_ name: String) {
        let shot = XCUIScreen.main.screenshot().image
        let size = CGSize(width: shot.size.width * 0.8, height: shot.size.height * 0.8)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in shot.draw(in: CGRect(origin: .zero, size: size)) }
        var rest = Substring(small.jpegData(compressionQuality: 0.45)!.base64EncodedString())
        while !rest.isEmpty { print("SHOT|\(name)|\(rest.prefix(3000))"); rest = rest.dropFirst(3000) }
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: iPad

    private var fillsWindow: Bool {
        let window = app.windows.firstMatch.frame, video = app.webViews.firstMatch.frame
        return abs(video.width - window.width) < 1 && abs(video.height - window.height) < 1
    }

    private func searchOnPad(_ text: String) {
        let field = app.textFields["search"]
        XCTAssertTrue(field.waitForExistence(timeout: 40), "The sidebar should be there")
        field.tap()
        field.typeText(text + "\n")
    }

    /// The sidebar, columns, the video's page, full screen and the keyboard.
    func testPad() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.terminate()
        app.launchArguments += ["-controlsSeconds", "20"]
        app.launch()
        searchOnPad("linus tech tips")
        let videos = app.buttons.matching(identifier: "video")
        XCTAssertTrue(videos.firstMatch.waitForExistence(timeout: 40))
        sleep(3)
        capture("pad search")
        XCTAssertEqual(videos.element(boundBy: 0).frame.minY, videos.element(boundBy: 1).frame.minY, accuracy: 1,
                       "Videos should stand side by side")
        let second = videos.element(boundBy: 1).label
        videos.element(boundBy: 1).press(forDuration: 1.5)
        XCTAssertTrue(app.buttons["Open in background tab"].waitForExistence(timeout: 5))
        capture("pad menu")
        app.buttons["Open in background tab"].tap()
        let open = app.buttons.matching(identifier: "open-video")
        XCTAssertTrue(open.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(open.firstMatch.label, second, "The one that was pressed should open")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        capture("pad portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)

        searchOnPad("https://youtu.be/dQw4w9WgXcQ")
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 20))
        XCTAssertEqual(open.count, 2)
        let error = app.staticTexts["player-error"], position = app.sliders["Position"]
        let settled = expectation(for: NSPredicate { _, _ in error.exists || position.exists }, evaluatedWith: nil)
        wait(for: [settled], timeout: 45)
        print("PLAYBACK RESULT:", error.exists ? "refused: \(error.label)" : "playing")
        XCTAssertTrue(app.staticTexts.matching(identifier: "comment").firstMatch.waitForExistence(timeout: 30),
                      "Comments should show beside the video")
        capture("pad watch")
        XCTAssertFalse(fillsWindow, "Holding it sideways should not fill the screen")
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
        capture("pad watch portrait")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(2)

        app.typeKey("f", modifierFlags: [])
        sleep(2)
        let byKey = fillsWindow
        capture("pad full screen")
        app.typeKey(.escape, modifierFlags: [])
        sleep(2)
        let leftByKey = !fillsWindow
        var times: [String] = []
        if !error.exists {
            app.typeKey("5", modifierFlags: [])
            sleep(2)
            app.typeKey(" ", modifierFlags: [])
            sleep(2)
            func time() { times.append(position.exists ? "\(position.value ?? "-")" : "hidden") }
            time()
            app.typeKey(.rightArrow, modifierFlags: [])
            sleep(2)
            time()
            app.typeKey(.leftArrow, modifierFlags: [])
            app.typeKey(.leftArrow, modifierFlags: [])
            sleep(2)
            time()
        }
        print("READING keys: f", byKey, "escape", leftByKey, "times", times)

        let video = app.webViews.firstMatch
        func drag(_ from: CGFloat, _ to: CGFloat) {
            video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.05, thenDragTo: video.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            sleep(2)
        }
        drag(0.75, 0.2)
        XCTAssertTrue(fillsWindow, "Swiping up should fill the screen")
        drag(0.3, 0.7)
        XCTAssertFalse(fillsWindow, "Swiping down should leave full screen")
        drag(0.3, 0.8)
        XCTAssertTrue(app.buttons["Close video"].waitForExistence(timeout: 5), "It should shrink to the corner")
        capture("pad corner")
        app.buttons["Hide sidebar"].tap()
        sleep(2)
        capture("pad without sidebar")
        app.buttons["Show sidebar"].firstMatch.tap()
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 5))
        for name in ["Subscriptions", "Library", "Home"] {
            app.buttons.matching(identifier: "page").matching(NSPredicate(format: "label == %@", name)).firstMatch.tap()
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))
        }
        app.buttons["Close video"].tap()
        XCTAssertTrue(byKey && leftByKey, "F and Escape should work")
        if times.count == 3, !times.contains("hidden") { XCTAssertEqual(Set(times).count, 3, "The arrows should move: \(times)") }
    }

    /// Becomes as narrow as an iPhone and back while a video plays.
    func testPadNarrow() {
        XCUIDevice.shared.orientation = .landscapeLeft
        app.terminate()
        app.launchArguments += ["-squeezes", "-controlsSeconds", "20"]
        app.launch()
        searchOnPad("https://youtu.be/dQw4w9WgXcQ?t=40")
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 20))
        let error = app.staticTexts["player-error"], position = app.sliders["Position"]
        let settled = expectation(for: NSPredicate { _, _ in error.exists || position.exists }, evaluatedWith: nil)
        wait(for: [settled], timeout: 45)
        sleep(4)
        capture("before narrow")
        app.buttons["Squeeze"].tap()
        XCTAssertTrue(app.buttons["Browse videos"].waitForExistence(timeout: 10), "It should look as on the iPhone")
        sleep(4)
        capture("narrow")
        app.buttons["Browse videos"].tap()
        XCTAssertTrue(app.tabBars.buttons["Search"].waitForExistence(timeout: 5))
        sleep(2)
        capture("narrow browsing")
        app.buttons["Squeeze"].tap()
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 10))
        sleep(4)
        capture("wide again")
        app.buttons.matching(identifier: "open-video").firstMatch.tap()
        sleep(4)
        capture("wide watching")
        print("READING narrow:", error.exists ? "refused" : "position \(position.exists ? "\(position.value ?? "-")" : "hidden")")
    }

    func testPadSync() throws {
        app.terminate()
        try OtherDevice(name: "Mac").check(app, capture: capture)
    }
}
