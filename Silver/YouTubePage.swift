import Combine
import SwiftUI
import WebKit

struct PageEvent: Identifiable {
    enum Kind: String {
        case adStripped = "ad-stripped"
        case adFallback = "ad-fallback"
        case history
        case segmentsLoaded = "segments-loaded"
        case segmentSkipped = "segment-skipped"
        case started
        case quality
        case captions
        case background
        /// Where a video goes on, if something else decided that.
        case position
        /// A page whose contents were not understood.
        case unread
        case error
    }

    let id = UUID()
    let date = Date()
    let kind: Kind
    let detail: String
}

struct PageError: LocalizedError {
    let errorDescription: String?
    /// Only slow so far, as opposed to refused.
    let mayStillStart: Bool
    init(_ message: String, mayStillStart: Bool = false) {
        errorDescription = message
        self.mayStillStart = mayStillStart
    }
}

/// The one real YouTube page behind the native interface. It supplies feed
/// data and plays the video, so both use YouTube's own session and player.
@MainActor
final class YouTubePage: NSObject, ObservableObject {
    static let home = URL(string: "https://m.youtube.com/")!
    /// The page always believes it is this wide and is scaled to fit on screen.
    /// YouTube picks quality from the player's size, so a small one looks bad.
    static let width: CGFloat = 854
    private static let maxEvents = 200

    let webView: WKWebView
    var onState: ((PlaybackState) -> Void)?
    /// Called when the page starts over, which ends any video.
    var onReset: (() -> Void)?
    var onAccountChange: (() -> Void)?

    @Published private(set) var isSignedIn = false
    /// Changes when the account does, so feeds know to reload.
    @Published private(set) var session = 0
    @Published private(set) var accounts: [Account] = []
    @Published private(set) var events: [PageEvent] = []
    @Published private(set) var counts: [PageEvent.Kind: Int] = [:]
    @Published private(set) var toast: String?
    private(set) var toastUndo: (() -> Void)?
    @Published var blocksAds: Bool {
        didSet {
            UserDefaults.standard.set(blocksAds, forKey: "blocksAds")
            installScripts()
            loadHome()
        }
    }

    private var isLoaded = false
    private var login: String?
    private var toastTask: Task<Void, Never>?

    override init() {
        blocksAds = UserDefaults.standard.object(forKey: "blocksAds") as? Bool ?? true
        let config = Self.configuration()
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: Self.width, height: Self.width * 9 / 16),
            configuration: config)
        super.init()

        // Isolated from the page, which can neither see nor call it.
        config.userContentController.addScriptMessageHandler(
            ScriptBridge(page: self), contentWorld: .defaultClient, name: "silver")
        installScripts()
        webView.navigationDelegate = self
        #if os(macOS)
        webView.customUserAgent = Self.phoneBrowser
        webView.underPageBackgroundColor = .black
        #else
        if Platform.isPad { webView.customUserAgent = Self.phoneBrowser }
        webView.isUserInteractionEnabled = false // Native controls sit on top.
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        #if DEBUG
        if #available(iOS 16.4, macOS 13.3, *) { webView.isInspectable = true }
        #endif
        loadHome()
    }

    static func configuration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Keeps the login between launches.
        // A bare web view omits the Version and Safari tokens, and YouTube
        // serves unrecognised browsers a reduced page.
        #if os(macOS)
        config.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        // Off by default in Mac web views, with no public way to turn it on.
        config.preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
        #else
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.preferredContentMode = .mobile // The iPad asks for desktop sites.
        config.allowsPictureInPictureMediaPlayback = true
        let version = UIDevice.current.systemVersion
            .split(separator: ".").prefix(2).joined(separator: ".")
        config.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"
        #endif
        return config
    }

    /// Asks for YouTube's mobile site, which is the one this app understands.
    /// Desktop browsers are sent to the other, and tablets may be.
    private static let phoneBrowser = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    static func script(_ name: String, world: WKContentWorld) -> WKUserScript {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8)
        else { fatalError("Missing bundled script \(name).js") }
        return WKUserScript(
            source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: world)
    }

    private func installScripts() {
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        if blocksAds { controller.addUserScript(Self.script("adblock", world: .page)) }
        controller.addUserScript(Self.script("player", world: .page))
        controller.addUserScript(Self.script("bridge", world: .defaultClient))
        #if DEBUG
        // The virtual Macs that run the tests cannot decode newer video formats.
        if ProcessInfo.processInfo.arguments.contains("-onlyH264") {
            controller.addUserScript(WKUserScript(source: """
                for (const Source of [window.MediaSource, window.ManagedMediaSource]) {
                  const supports = Source?.isTypeSupported.bind(Source);
                  if (supports) Source.isTypeSupported = (type) => !/vp0?9|av01/.test(type) && supports(type);
                }
                """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        #endif
    }

    // MARK: Loading

    func loadHome() {
        onReset?()
        load(Self.home)
    }

    private func load(_ url: URL) {
        isLoaded = false
        webView.load(URLRequest(url: url))
    }

    // MARK: Account

    static func loginCookie() async -> String? {
        await WKWebsiteDataStore.default().httpCookieStore.allCookies()
            .first { $0.name == "LOGIN_INFO" && $0.domain.hasSuffix("youtube.com") }?.value
    }

    /// Call before showing YouTube's site, where the account can be changed.
    func willShowSite() async { login = await Self.loginCookie() }

    /// Reloads only if the account changed, to avoid interrupting a video.
    func didShowSite() async {
        if await Self.loginCookie() != login { await accountChanged() }
    }

    func accountChanged(opening url: URL? = nil) async {
        login = await Self.loginCookie()
        isSignedIn = login != nil
        accounts = []
        onAccountChange?()
        onReset?()
        load(url ?? Self.home)
        session += 1
    }

    func switchTo(_ account: Account) async {
        guard let path = account.switchPath,
              let url = URL(string: path, relativeTo: Self.home)?.absoluteURL else { return }
        await accountChanged(opening: url)
    }

    /// Forgets every account by clearing all website data on this device.
    func signOut() async {
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        await accountChanged()
    }

    func refreshAccounts() async {
        guard isSignedIn else { return accounts = [] }
        do {
            let list = try await accountList()
            if !Task.isCancelled { accounts = list }
        } catch {
            if !Task.isCancelled {
                record(.error, detail: "Accounts: \(error.localizedDescription)")
            }
        }
    }

    private func call(
        _ body: String, _ arguments: [String: Any] = [:], world: WKContentWorld? = nil
    ) async throws -> JSON {
        for _ in 0..<400 where !isLoaded {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard isLoaded else { throw PageError("YouTube took too long to load.") }
        return JSON(try await webView.callAsyncJavaScript(
            body, arguments: arguments, contentWorld: world ?? .page))
    }

    // MARK: Data

    func request(_ endpoint: String, _ body: [String: Any], retries: Bool = true) async throws -> JSON {
        let script = "return await window.__silver.request(endpoint, body)"
        let arguments: [String: Any] = ["endpoint": endpoint, "body": body]
        let reply: JSON
        do {
            reply = try await call(script, arguments)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if !retries { throw error }
            // The page may have navigated part-way through. Try once more.
            reply = try await call(script, arguments)
        }
        if let message = reply["error"].string { throw PageError(message) }
        let signedIn = reply["signedIn"].raw as? Bool ?? false
        if signedIn != isSignedIn { isSignedIn = signedIn }
        return try JSON(data: Data((reply["body"].string ?? "").utf8))
    }

    // MARK: Playback

    /// Starts a video, reusing the loaded player when possible because a full
    /// page load is the slowest part of starting one. Returns where it started.
    /// - Parameters:
    ///   - time: where to start. Zero leaves that to YouTube, which remembers
    ///     how far the account got.
    ///   - last: where to go on if YouTube then starts at the beginning.
    func play(_ id: String, at time: Double, orElse last: Double = 0) async throws -> Double {
        let arguments: [String: Any] = ["id": id, "time": time, "last": last]
        let start = Date()
        var method = "warm player"
        var reply = try? await call("return await window.__silver.play(id, true, time, last)", arguments)
        try Task.checkCancellation()

        if reply == nil || ["no-player", "timeout"].contains(reply?["status"].string) {
            method = "full page"
            load(watchPage(id, at: time))
            reply = try await call("return await window.__silver.play(id, false, time, last)", arguments)
            try Task.checkCancellation()
        }

        switch reply?["status"].string {
        case "playing":
            let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
            let position = reply?["time"].double ?? time
            record(.started, detail: "\(seconds)s, \(method), at \(Int(position)), asked \(Int(time)), last \(Int(last))")
            return position
        case "superseded":
            throw CancellationError()
        default:
            if let detail = reply?["detail"].string { record(.error, detail: "Did not start: \(detail)") }
            throw PageError(reply?["reason"].string ?? "The video did not start.",
                            mayStillStart: reply?["status"].string == "timeout")
        }
    }

    /// Also abandons a video that is still starting.
    func stop() {
        Task { _ = try? await call("window.__silver.stop(); return true") }
    }

    func control(_ action: String, _ value: Double = 0) {
        Task {
            _ = try? await call(
                "window.__silverControl(action, value); return true",
                ["action": action, "value": value], world: .defaultClient)
        }
    }

    /// Like `control`, but sent before the app goes on with anything else.
    func controlNow(_ action: String, _ value: Double = 0) {
        webView.callAsyncJavaScript("window.__silverControl(action, value)",
                                    arguments: ["action": action, "value": value], in: nil, in: .defaultClient)
    }

    func qualities() async -> [Quality] {
        let reply = try? await call("return window.__silver.quality()")
        return reply?["levels"].array.compactMap { level in
            guard let id = level["id"].string, let label = level["label"].string else { return nil }
            return Quality(id: id, label: label)
        } ?? []
    }

    func setQuality(_ id: String) async {
        _ = try? await call("window.__silver.setQuality(id); return true", ["id": id])
    }

    func captions() async -> ([CaptionTrack], [CaptionLanguage]) {
        guard let reply = try? await call("return window.__silver.captions()") else { return ([], []) }
        let tracks = reply["tracks"].array.compactMap { track -> CaptionTrack? in
            guard let id = track["id"].string, let language = track["language"].string else { return nil }
            return CaptionTrack(id: id, name: track["name"].string ?? language, language: language,
                                isAutomatic: track["automatic"].raw as? Bool ?? false)
        }
        let languages = reply["languages"].array.compactMap { item -> CaptionLanguage? in
            guard let id = item["id"].string else { return nil }
            return CaptionLanguage(id: id, name: item["name"].string ?? id)
        }
        return (tracks, languages)
    }

    /// Returns whether the player's caption support was ready to take it.
    func setCaptions(_ id: String?, translation: CaptionLanguage?) async -> Bool {
        let reply = try? await call(
            "return await window.__silver.setCaptions(id, translation)",
            ["id": id ?? "", "translation": translation.map { ["id": $0.id, "name": $0.name] } ?? [:]])
        return reply?.raw as? Bool ?? false
    }

    func setCaptionStyle(_ style: CaptionSettings) async {
        let colors: [CaptionSettings.Color: String] = [
            .white: "#fff", .yellow: "#ff0", .green: "#0f0", .cyan: "#0ff",
        ]
        let opacities: [CaptionSettings.Background: Double] = [.none: 0, .shaded: 0.75, .solid: 1]
        _ = try? await call(
            "window.__silver.setCaptionStyle(size, color, opacity); return true",
            ["size": style.size, "color": colors[style.color] ?? "#fff",
             "opacity": opacities[style.background] ?? 0.75])
    }

    /// Logs what YouTube offered and delivered, to explain a poor picture.
    func recordQuality() async {
        guard let reply = try? await call("return window.__silver.quality()") else { return }
        let labels = reply["levels"].array.compactMap { $0["label"].string }.joined(separator: " ")
        record(.quality, detail: "\(reply["picture"].string ?? "?"), \(reply["source"].string ?? "?"), "
            + "player \(reply["player"].string ?? "?"), offered: \(labels.isEmpty ? "none" : labels)")
    }

    // MARK: Diagnostics

    func record(_ kind: PageEvent.Kind, detail: String = "") {
        counts[kind, default: 0] += 1
        events.append(PageEvent(kind: kind, detail: detail))
        if events.count > Self.maxEvents { events.removeFirst() }
    }

    func show(_ message: String, undo: (() -> Void)? = nil) {
        toastUndo = undo
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            // Tests on slow machines need longer to reach the button.
            let undoSeconds = UserDefaults.standard.object(forKey: "undoSeconds") == nil
                ? 6 : UserDefaults.standard.double(forKey: "undoSeconds")
            try? await Task.sleep(nanoseconds: UInt64((undo == nil ? 2.5 : undoSeconds) * 1_000_000_000))
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    func undo() {
        toast = nil
        toastUndo?()
        toastUndo = nil
    }
}

extension YouTubePage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        navigationAction.request.url.map(isWebLink) == true ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        isLoaded = true
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        if (error as NSError).code != NSURLErrorCancelled {
            record(.error, detail: error.localizedDescription)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        record(.error, detail: "Web process ended; reloading")
        loadHome()
    }
}

/// Rejects youtube:// and similar links that jump to the official app.
func isWebLink(_ url: URL) -> Bool {
    ["http", "https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "")
}
