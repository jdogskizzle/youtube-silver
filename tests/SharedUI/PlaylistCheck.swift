import XCTest

/// Plays from a playlist and lets it go on by itself.
struct PlaylistCheck {
    /// Its first video plays on most build servers.
    static let link = "https://www.youtube.com/playlist?list=OLAK5uy_nXAVoaa-qQkMOj5heXM-nlb3QbyPYjlvQ"
    let app: XCUIApplication
    let capture: (String) -> Void
    let press: (XCUIElement) -> Void
    /// Brings up the controls over the video.
    let wake: () -> Void
    /// Goes to shortly before the end.
    let goToEnd: () -> Void

    /// Starts once a playlist was opened.
    func run(row: String) {
        let rows = app.descendants(matching: .any).matching(identifier: row)
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 40), "The playlist should list its videos")
        sleep(3)
        capture("playlist")
        press(rows.firstMatch)
        XCTAssertTrue(app.staticTexts["watch-title"].waitForExistence(timeout: 20))
        let error = app.staticTexts["player-error"]
        let position = app.sliders["Position"]
        for _ in 0..<25 where !error.exists && !position.exists { wake() }
        capture("playing from playlist")
        let first = title
        guard !error.exists else { return print("READING refused:", text(error)) }

        // A slow screenshot can outlast the controls.
        for _ in 0..<5 where !position.exists { wake() }
        goToEnd()
        for _ in 0..<60 where title == first || title.isEmpty { sleep(1) }
        if title == first { capture("still on the first") }
        print("READING went from", first, "to", title)
        XCTAssertNotEqual(title, first, "The next video should follow")
        sleep(5)
        capture("next in playlist")
    }

    var title: String {
        let element = app.staticTexts["watch-title"]
        return element.exists ? text(element) : ""
    }

    private func text(_ element: XCUIElement) -> String {
        element.label.isEmpty ? element.value as? String ?? "" : element.label
    }
}
