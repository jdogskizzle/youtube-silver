import XCTest

/// Runs the app against the real YouTube, signed out.
final class SilverUITests: XCTestCase {
    func testSearchAndOpenVideo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 40), "Home should offer sign-in")
        capture(app, "home")

        app.buttons["Account"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Open YouTube"].waitForExistence(timeout: 5))
        capture(app, "account")
        app.buttons["Done"].tap()

        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("lofi music\n")
        let video = app.buttons["video"].firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 30), "Search should list videos")
        capture(app, "search")

        let title = video.label
        video.tap()
        let heading = app.staticTexts["watch-title"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        XCTAssertEqual(heading.label, title)

        // YouTube refuses playback to many build servers, so either outcome is
        // accepted. The log records which one happened.
        let error = app.staticTexts["player-error"]
        let position = app.sliders["Position"]
        let settled = expectation(for: NSPredicate { _, _ in error.exists || position.exists },
                                  evaluatedWith: nil)
        wait(for: [settled], timeout: 45)
        print("PLAYBACK RESULT:", error.exists ? "refused: \(error.label)" : "playing")
        capture(app, "watch")

        app.buttons["Minimize"].tap()
        XCTAssertTrue(app.buttons["Close tab"].waitForExistence(timeout: 5))
        capture(app, "mini")

        app.buttons["More"].firstMatch.tap()
        let newTab = app.buttons["Open in new tab"]
        if !newTab.waitForExistence(timeout: 5) { print("SCREEN", app.debugDescription) }
        newTab.tap()
        app.buttons["Tabs"].tap()
        let tabs = app.buttons.matching(identifier: "tab")
        XCTAssertTrue(tabs.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 2)
        capture(app, "tabs")
        tabs.element(boundBy: 1).tap()
        XCTAssertTrue(heading.waitForExistence(timeout: 5))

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

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
