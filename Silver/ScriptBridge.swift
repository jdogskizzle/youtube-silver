import WebKit

/// Answers messages from the isolated script. Holds the page weakly because
/// WebKit retains message handlers for as long as the web view lives.
@MainActor
final class ScriptBridge: NSObject, WKScriptMessageHandlerWithReply {
    private weak var page: YouTubePage?
    private let sponsorBlock = SponsorBlockService()

    init(page: YouTubePage) {
        self.page = page
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard let page = page, let body = message.body as? [String: Any],
              let type = body["type"] as? String
        else { return (nil, "Bad message") }

        switch type {
        case "state":
            let json = JSON(body)
            page.onState?(PlaybackState(
                time: json["time"].double ?? 0,
                duration: json["duration"].double ?? 0,
                isPaused: body["paused"] as? Bool ?? true,
                isBuffering: body["buffering"] as? Bool ?? false,
                isEnded: body["ended"] as? Bool ?? false,
                rate: json["rate"].double ?? 1,
                height: Int(json["height"].double ?? 0)))
            return (nil, nil)

        case "event":
            guard let kind = (body["kind"] as? String).flatMap(PageEvent.Kind.init(rawValue:))
            else { return (nil, "Unknown event") }
            page.record(kind, detail: body["detail"] as? String ?? "")
            return (nil, nil)

        case "segments":
            guard let videoID = body["videoID"] as? String else { return (nil, "No video ID") }
            do {
                let segments = try await sponsorBlock.segments(for: videoID)
                page.record(.segmentsLoaded, detail: "\(segments.count) for \(videoID)")
                let reply = segments.map { segment -> [String: Any] in
                    ["id": segment.UUID, "category": segment.category,
                     "start": segment.segment[0], "end": segment.segment[1]]
                }
                return (reply, nil)
            } catch {
                page.record(.error, detail: "SponsorBlock: \(error.localizedDescription)")
                return (nil, error.localizedDescription)
            }

        default:
            return (nil, "Unknown message")
        }
    }
}
