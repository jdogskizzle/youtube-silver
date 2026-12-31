import WebKit

/// Answers messages from the isolated script. Holds the tab weakly because
/// WebKit retains message handlers for as long as the web view lives.
@MainActor
final class ScriptBridge: NSObject, WKScriptMessageHandlerWithReply {
    private weak var tab: WebTab?
    private let sponsorBlock = SponsorBlockService()

    init(tab: WebTab) {
        self.tab = tab
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard let tab = tab, let body = message.body as? [String: Any],
              let type = body["type"] as? String
        else { return (nil, "Bad message") }

        switch type {
        case "event":
            guard let kind = (body["kind"] as? String).flatMap(TabEvent.Kind.init(rawValue:))
            else { return (nil, "Unknown event") }
            tab.record(kind, detail: body["detail"] as? String ?? "")
            return (nil, nil)

        case "segments":
            guard let videoID = body["videoID"] as? String else { return (nil, "No video ID") }
            do {
                let segments = try await sponsorBlock.segments(for: videoID)
                tab.record(.segmentsLoaded, detail: "\(segments.count) for \(videoID)")
                let reply = segments.map { segment -> [String: Any] in
                    ["id": segment.UUID, "category": segment.category,
                     "start": segment.segment[0], "end": segment.segment[1]]
                }
                return (reply, nil)
            } catch {
                tab.record(.error, detail: "SponsorBlock: \(error.localizedDescription)")
                return (nil, error.localizedDescription)
            }

        default:
            return (nil, "Unknown message")
        }
    }
}
