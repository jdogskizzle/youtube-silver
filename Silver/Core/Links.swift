import Foundation

/// Where a video plays. Naming a time overrules the one YouTube remembers, so
/// this only does so if there is one.
func watchPage(_ id: String, at time: Double) -> URL {
    URL(string: "https://m.youtube.com/watch?v=\(id)" + (time > 0 ? "&t=\(Int(time))s" : ""))!
}

/// Text with tappable parts, such as a description or comment.
struct RichText: Equatable {
    struct Link: Equatable {
        /// Counted in UTF-16 units, as YouTube does.
        let start: Int
        let length: Int
        let url: URL
    }

    let text: String
    var links: [Link] = []

    init(text: String, links: [Link] = []) {
        self.text = text
        self.links = links
    }

    /// Reads either form YouTube uses: one string with marked ranges, or a
    /// list of pieces that may each have a link.
    init?(_ json: JSON) {
        guard let whole = json.text else { return nil }
        text = whole
        if json["content"].exists {
            links = json["commandRuns"].array.compactMap { run in
                guard let start = run["startIndex"].double, let length = run["length"].double,
                      let url = RichText.url(run["onTap"]) else { return nil }
                return Link(start: Int(start), length: Int(length), url: url)
            }
        } else {
            var position = 0
            for run in json["runs"].array {
                let length = (run["text"].string ?? "").utf16.count
                if let url = RichText.url(run["navigationEndpoint"]) {
                    links.append(Link(start: position, length: length, url: url))
                }
                position += length
            }
        }
    }

    private static func url(_ command: JSON) -> URL? {
        let watch = command.first("watchEndpoint")
        if let id = watch["videoId"].string {
            let time = watch["startTimeSeconds"].double.map { "&t=\(Int($0))" } ?? ""
            return URL(string: "https://www.youtube.com/watch?v=\(id)\(time)")
        }
        if let id = command.first("browseId").string, id.hasPrefix("UC") {
            return URL(string: "https://www.youtube.com/channel/\(id)")
        }
        let address = command.first("urlEndpoint")["url"].string
            ?? command.first("webCommandMetadata")["url"].string
        return address.flatMap { URL(string: $0, relativeTo: LinkTarget.site)?.absoluteURL }
    }
}

/// What following a link should do.
enum LinkTarget: Equatable {
    case video(String, time: Double?, playlist: String? = nil)
    case playlist(String)
    case channel(String)
    case search(String)
    /// A YouTube address that only YouTube can say more about, such as @name.
    case lookUp(URL)
    case web(URL)

    static let site = URL(string: "https://www.youtube.com")!

    init(_ url: URL) {
        let host = url.host?.lowercased() ?? ""
        let query = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let path = url.path.split(separator: "/").map(String.init)
        let time = (value("t") ?? value("start")).flatMap(LinkTarget.seconds)

        // Mixes, which start with RD, are made up on the spot and have no list.
        let list = value("list").flatMap { $0.hasPrefix("RD") ? nil : $0 }

        if host == "youtu.be", let id = path.first {
            self = .video(id, time: time, playlist: list)
            return
        }
        guard host == "youtube.com" || host.hasSuffix(".youtube.com"),
              host != "music.youtube.com", host != "studio.youtube.com" else {
            self = .web(url)
            return
        }
        switch path.first {
        case "redirect":
            // YouTube wraps outside links to count clicks. Go there directly.
            if let target = value("q").flatMap(URL.init(string:)),
               ["http", "https"].contains(target.scheme?.lowercased() ?? "") {
                self = LinkTarget(target)
            } else {
                self = .web(url)
            }
        case "watch":
            self = value("v").map { .video($0, time: time, playlist: list) } ?? .web(url)
        case "shorts" where path.count > 1, "live" where path.count > 1, "embed" where path.count > 1:
            self = .video(path[1], time: time)
        case "playlist":
            self = value("list").map { .playlist($0) } ?? .web(url)
        case "channel" where path.count > 1:
            self = .channel(path[1])
        case "hashtag" where path.count > 1:
            self = .search("#" + path[1])
        case "results":
            self = value("search_query").map { .search($0) } ?? .web(url)
        case "c", "user":
            self = .lookUp(url)
        case let name? where name.hasPrefix("@"):
            self = .lookUp(url)
        default:
            self = .web(url)
        }
    }

    /// Reads "83", "83s" or "1h2m3s".
    static func seconds(_ text: String) -> Double? {
        if let plain = Double(text) { return plain }
        var total = 0.0, digits = ""
        for character in text.lowercased() {
            if character.isNumber {
                digits.append(character)
            } else {
                guard let number = Double(digits), let unit = ["h": 3600.0, "m": 60, "s": 1][character]
                else { return nil }
                total += number * unit
                digits = ""
            }
        }
        return digits.isEmpty && total > 0 ? total : nil
    }
}
