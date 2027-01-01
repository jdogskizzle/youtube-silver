import XCTest

/// Acts as the person's other device, through a folder that stands in for iCloud.
struct OtherDevice {
    let name: String
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sync-\(UUID().uuidString)")
    private let id = "dQw4w9WgXcQ"
    private var file: URL { folder.appendingPathComponent("\(id).json") }
    private var device: [String: Any] { ["id": "other", "name": name] }
    private var now: Double { Date().timeIntervalSinceReferenceDate }

    var arguments: [String] { ["-syncFolder", folder.path, "-undoSeconds", "60", "-controlsSeconds", "60"] }

    init(name: String) throws {
        self.name = name
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func play(at time: Double) throws {
        var tab = read() ?? [
            "video": ["id": id, "title": "Never Gonna Give You Up", "isLive": false, "details": [String]()],
            "isOpen": true, "openChanged": now, "openDevice": device, "order": 0, "orderChanged": now,
        ]
        tab["watch"] = ["time": time, "duration": 213, "isPlaying": true, "rate": 1,
                        "session": now, "changed": now, "device": device]
        try write(tab)
    }

    /// Stops where the other device has got to.
    func pause(at time: Double) throws {
        var tab = try XCTUnwrap(read())
        var watch = try XCTUnwrap(tab["watch"] as? [String: Any])
        (watch["time"], watch["isPlaying"], watch["changed"]) = (time, false, now)
        tab["watch"] = watch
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
        try close()
        XCTAssertTrue(undo.waitForExistence(timeout: 15), "It should close here as well")
        capture("sync closed")
        #if os(iOS)
        undo.tap()
        #else
        undo.click()
        #endif
        for _ in 0..<15 where !isOpen { sleep(1) }
        XCTAssertTrue(isOpen, "Undo should reopen it everywhere")
        capture("sync undone")
    }

    /// Prints each position stored, by either device, for that long or until
    /// the check holds. Returns those that the app stored.
    @discardableResult
    private func follow(_ seconds: Double, until isDone: () -> Bool = { false }) -> [Double] {
        var found: [Double] = []
        var last = ""
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !isDone() {
            if let watch = read()?["watch"] as? [String: Any], let time = watch["time"] as? Double {
                let isApp = (watch["device"] as? [String: Any])?["id"] as? String != "other"
                let line = "\(isApp ? "app" : "other") \(time) of \(watch["duration"] ?? "?") playing \(watch["isPlaying"] ?? "?")"
                if line != last {
                    print("READING stored:", line)
                    if isApp { found.append(time) }
                }
                last = line
            }
            usleep(100_000)
        }
        return found
    }

    /// Goes back and forth, as when walking from one device to the other.
    /// - Parameter toggle: pauses the video here, or plays it.
    func checkHandover(_ app: XCUIApplication, capture: (String) -> Void, toggle: () -> Void) throws {
        try play(at: 60)
        app.launchArguments = arguments + app.launchArguments
        app.launch()
        let button = app.buttons["Continue here"].firstMatch
        for _ in 0..<5 where !button.waitForExistence(timeout: 8) { try play(at: 60) }
        #if os(iOS)
        button.tap()
        #else
        button.click()
        #endif
        let error = app.staticTexts["player-error"]
        var stored = follow(45) { appPosition != nil || error.exists }
        guard !error.exists else { return print("READING refused:", error.label) }
        stored += follow(8)
        toggle()
        stored += follow(8) { appPosition == nil }
        stored += follow(3)
        XCTAssertGreaterThan(stored.min() ?? 0, 55, "It should go on where the other device was")
        capture("handover paused here")

        for round in 1...2 {
            let start = Double(40 + round * 50)
            try play(at: start)
            stored = follow(12)
            capture("handover playing there \(round)")
            try pause(at: start + 12)
            stored += follow(8)
            XCTAssertEqual(stored, [], "Only the device that plays should store the position")
            capture("handover paused there \(round)")
            toggle()
            stored = follow(40) { appPosition != nil || error.exists }
            stored += follow(8)
            capture("handover back here \(round)")
            guard !error.exists else { return print("READING refused:", error.label) }
            XCTAssertGreaterThan(stored.min() ?? 0, start + 10, "It should go on where the other device stopped")
            toggle()
            follow(5) { appPosition == nil }
        }
    }
}
