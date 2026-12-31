import Combine
import UIKit
import WebKit

struct PageEvent: Identifiable {
    enum Kind: String {
        case adStripped = "ad-stripped"
        case adFallback = "ad-fallback"
        case history
        case segmentsLoaded = "segments-loaded"
        case segmentSkipped = "segment-skipped"
        case started
        case error
    }

    let id = UUID()
    let date = Date()
    let kind: Kind
    let detail: String
}

struct PageError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// The one real YouTube page behind the native interface. It supplies feed
/// data and plays the video, so both use YouTube's own session and player.
@MainActor
final class YouTubePage: NSObject, ObservableObject {
    static let home = URL(string: "https://m.youtube.com/")!
    private static let maxEvents = 200

    let webView: WKWebView
    var onState: ((PlaybackState) -> Void)?
    /// Called when the page starts over, which ends any video.
    var onReset: (() -> Void)?

    @Published private(set) var isSignedIn = false
    /// Changes when the account does, so feeds know to reload.
    @Published private(set) var session = 0
    @Published private(set) var events: [PageEvent] = []
    @Published private(set) var counts: [PageEvent.Kind: Int] = [:]
    @Published private(set) var toast: String?
    @Published var blocksAds: Bool {
        didSet {
            UserDefaults.standard.set(blocksAds, forKey: "blocksAds")
            installScripts()
            loadHome()
        }
    }

    private var isLoaded = false
    private var toastTask: Task<Void, Never>?

    override init() {
        blocksAds = UserDefaults.standard.object(forKey: "blocksAds") as? Bool ?? true
        let config = Self.configuration()
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        // Isolated from the page, which can neither see nor call it.
        config.userContentController.addScriptMessageHandler(
            ScriptBridge(page: self), contentWorld: .defaultClient, name: "silver")
        installScripts()
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false // Native controls sit on top.
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        loadHome()
    }

    static func configuration() -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // Keeps the login between launches.
        config.allowsInlineMediaPlayback = true
        // A bare web view omits the Version and Safari tokens, and YouTube
        // serves unrecognised browsers a reduced page.
        let version = UIDevice.current.systemVersion
            .split(separator: ".").prefix(2).joined(separator: ".")
        config.applicationNameForUserAgent = "Version/\(version) Mobile/15E148 Safari/604.1"
        return config
    }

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
        controller.addUserScript(Self.script("sponsorblock", world: .defaultClient))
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

    /// Reloads only if the account changed, to avoid interrupting a video.
    func accountMayHaveChanged() async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        let signedIn = cookies.contains {
            $0.name == "LOGIN_INFO" && $0.domain.hasSuffix("youtube.com")
        }
        guard signedIn != isSignedIn else { return }
        isSignedIn = signedIn
        loadHome()
        session += 1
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

    func request(_ endpoint: String, _ body: [String: Any]) async throws -> JSON {
        let script = "return await window.__silver.request(endpoint, body)"
        let arguments: [String: Any] = ["endpoint": endpoint, "body": body]
        let reply: JSON
        do {
            reply = try await call(script, arguments)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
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
    /// page load is the slowest part of starting one.
    func play(_ id: String) async throws {
        let start = Date()
        var method = "warm player"
        var reply = try? await call("return await window.__silver.play(id, true)", ["id": id])
        try Task.checkCancellation()

        if reply == nil || ["no-player", "timeout"].contains(reply?["status"].string) {
            method = "full page"
            load(URL(string: "https://m.youtube.com/watch?v=\(id)")!)
            reply = try await call("return await window.__silver.play(id, false)", ["id": id])
            try Task.checkCancellation()
        }

        switch reply?["status"].string {
        case "playing":
            let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
            record(.started, detail: "\(seconds)s, \(method)")
        case "superseded":
            throw CancellationError()
        default:
            throw PageError(reply?["reason"].string ?? "The video did not start.")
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

    // MARK: Diagnostics

    func record(_ kind: PageEvent.Kind, detail: String = "") {
        counts[kind, default: 0] += 1
        events.append(PageEvent(kind: kind, detail: detail))
        if events.count > Self.maxEvents { events.removeFirst() }
        if kind == .segmentSkipped { show("Skipped \(detail)") }
    }

    private func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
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
