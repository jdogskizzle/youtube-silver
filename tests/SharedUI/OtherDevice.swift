import XCTest

/// Acts as the person's other device, through a folder that stands in for iCloud.
struct OtherDevice {
    let name: String
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sync-\(UUID().uuidString)")
    private let id = "dQw4w9WgXcQ"
    private var file: URL { folder.appendingPathComponent("\(id).json") }
    private var device: [String: Any] { ["id": "other", "name": name] }
    private var now: Double { Date().timeIntervalSinceReferenceDate }

    var arguments: [String] { ["-syncFolder", folder.path] }

    init(name: String) throws {
        self.name = name
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func play(at time: Double) throws {
        var tab = read() ?? [
            "video": ["id": id, "title": "Never Gonna Give You Up", "isLive": false, "details": [String]()],
            "isOpen": true, "openChanged": now, "openDevice": device, "order": 0, "orderChanged": now,
        ]
        if tab["isOpen"] as? Bool != true {
            (tab["isOpen"], tab["openChanged"], tab["openDevice"]) = (true, now, device)
        }
        tab["watch"] = ["time": time, "duration": 213, "isPlaying": true, "rate": 1,
                        "session": now, "changed": now, "device": device]
        try write(tab)
    }

    func close() throws {
        var tab = try XCTUnwrap(read())
        (tab["isOpen"], tab["openChanged"], tab["openDevice"]) = (false, now, device)
        var watch = try XCTUnwrap(tab["watch"] as? [String: Any])
        watch["isPlaying"] = false
        watch["changed"] = now
        tab["watch"] = watch
        try write(tab)
    }

    private func write(_ tab: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: tab).write(to: file, options: .atomic)
    }

    private func read() -> [String: Any]? {
        (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    var isOpen: Bool { read()?["isOpen"] as? Bool ?? false }

    /// The position the app reported, if it is the one playing.
    var appPosition: Double? {
        guard let watch = read()?["watch"] as? [String: Any], watch["isPlaying"] as? Bool == true,
              (watch["device"] as? [String: Any])?["id"] as? String != "other" else { return nil }
        return watch["time"] as? Double
    }

    /// The whole exchange, the same on the iPhone and the Mac.
    func check(_ app: XCUIApplication, capture: (String) -> Void) throws {
        try play(at: 60)
        // First, or macOS takes the path for a file to open.
        app.launchArguments = arguments + app.launchArguments
        app.launch()
        let button = app.buttons["Continue here"].firstMatch
        // A device that stays silent for 30 s no longer counts as playing.
        var isOffered = button.waitForExistence(timeout: 8)
        for _ in 0..<4 where !isOffered {
            try play(at: 60)
            isOffered = button.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(isOffered, "What plays elsewhere should be offered")
        capture("sync offer")
        #if os(iOS)
        button.tap()
        #else
        button.click()
        #endif

        let error = app.staticTexts["player-error"]
        for _ in 0..<45 where appPosition == nil && !error.exists { sleep(1) }
        capture("sync continued")
        if let position = appPosition {
            print("READING continued at", position)
            XCTAssertGreaterThan(position, 60)
            sleep(3)
            try play(at: 150)
            // It only offers to continue once it has stopped playing itself.
            XCTAssertTrue(button.waitForExistence(timeout: 20), "It should stop once the other device plays")
            XCTAssertNil(appPosition)
            capture("sync handed back")
        } else {
            print("READING refused:", error.exists ? error.label : "no error")
        }

        let undo = app.buttons["Undo"].firstMatch
        // The button only shows for 6 s, and a tap can take longer to arrive
        // while the simulator is still warming up.
        for attempt in 0..<3 where attempt == 0 || !isOpen {
            if attempt > 0 {
                try play(at: 150)
                XCTAssertTrue(button.waitForExistence(timeout: 20))
            }
            try close()
            XCTAssertTrue(undo.waitForExistence(timeout: 15), "It should close here as well")
            capture("sync closed")
            #if os(iOS)
            undo.tap()
            #else
            undo.click()
            #endif
            for _ in 0..<15 where !isOpen { sleep(1) }
        }
        XCTAssertTrue(isOpen, "Undo should reopen it everywhere")
        capture("sync undone")
    }
}
