import CryptoKit
import Foundation
import NaturalLanguage

/// Talks to the SponsorBlock and DeArrow servers. Lookups send only the first
/// four characters of a video ID's hash, so the server answers for many videos
/// at once and cannot tell which one was wanted.
@MainActor
final class CommunityData: ObservableObject {
    private var brandings: [String: Branding] = [:]
    private var labels: [String: [String: SegmentCategory]] = [:]
    private var requests: [URL: Task<Data, Error>] = [:]
    private var english: [String: Bool] = [:]

    // MARK: SponsorBlock

    func segments(for id: String, server: String) async throws -> [Segment] {
        let categories = SegmentCategory.allCases.map { URLQueryItem(name: "category", value: $0.rawValue) }
        let actions = ["skip", "mute", "full", "poi", "chapter"]
            .map { URLQueryItem(name: "actionType", value: $0) }
        let data = try await fetch(server, "/api/skipSegments/" + prefix(id), categories + actions)
        return try Segment.parse(data, videoID: id)
    }

    /// The category a whole video belongs to, for marking its thumbnail.
    func label(for id: String, server: String) async -> SegmentCategory? {
        let prefix = self.prefix(id)
        if let known = labels[prefix] { return known[id] }
        guard let data = try? await fetch(server, "/api/videoLabels/" + prefix),
              let videos = try? JSON(data: data).array else { return nil }
        var found: [String: SegmentCategory] = [:]
        for video in videos {
            if let id = video["videoID"].string,
               let category = video["segments"].array.first?["category"].string {
                found[id] = SegmentCategory(rawValue: category)
            }
        }
        labels[prefix] = found
        return found[id]
    }

    /// Tells the segment's submitter that it helped someone. Sends only its ID.
    func countSkip(of segment: Segment, server: String) {
        guard let url = url(server, "/api/viewedVideoSponsorTime",
                            [URLQueryItem(name: "UUID", value: segment.id)]) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    // MARK: Return YouTube Dislike

    /// Looked up by the video's full ID, as the service offers no other way.
    func votes(for id: String) async -> Votes? {
        guard let data = try? await fetch("https://returnyoutubedislikeapi.com", "/votes",
                                          [URLQueryItem(name: "videoId", value: id)]) else { return nil }
        return (try? JSON(data: data)).flatMap(Votes.init)
    }

    // MARK: DeArrow

    func cachedBranding(for id: String) -> Branding? { brandings[id] }

    func branding(for id: String, server: String) async -> Branding {
        if let branding = brandings[id] { return branding }
        do {
            let found = try Branding.parse(try await fetch(server, "/api/branding/" + prefix(id)))
            brandings.merge(found) { _, new in new }
            // Remember videos nobody has submitted for, too.
            if brandings[id] == nil { brandings[id] = Branding() }
            return brandings[id] ?? Branding()
        } catch {
            return Branding() // Not remembered, so it is tried again later.
        }
    }

    func isEnglish(_ title: String) -> Bool {
        if let known = english[title] { return known }
        // Detection is poor on names and short titles. As in DeArrow, a title
        // is foreign only if that is clear, with and without its last word.
        let foreign = clearlyForeignLanguage(title)
        let shorter = title.split(separator: " ").dropLast().joined(separator: " ")
        let result = foreign == nil
            || (!shorter.isEmpty && clearlyForeignLanguage(shorter) != foreign)
        english[title] = result
        return result
    }

    private func clearlyForeignLanguage(_ text: String) -> NLLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text.lowercased())
        let guesses = recognizer.languageHypotheses(withMaximum: 3)
        guard let best = guesses.max(by: { $0.value < $1.value }), best.key != .english,
              best.value > 0.8, guesses[.english, default: 0] < 0.1 else { return nil }
        return best.key
    }

    // MARK: Requests

    private func prefix(_ id: String) -> String {
        String(SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined().prefix(4))
    }

    private func url(_ server: String, _ path: String, _ query: [URLQueryItem]) -> URL? {
        var components = URLComponents(string: server + path)
        if !query.isEmpty { components?.queryItems = query }
        return components?.url
    }

    private func fetch(_ server: String, _ path: String, _ query: [URLQueryItem] = []) async throws -> Data {
        guard let url = url(server, path, query) else { throw URLError(.badURL) }
        // A video's title and thumbnail ask at the same time; share the reply.
        if let running = requests[url] { return try await running.value }
        let task = Task { () -> Data in
            var request = URLRequest(url: url)
            request.timeoutInterval = 7
            let (data, response) = try await URLSession.shared.data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: return data
            case 404: return Data("[]".utf8) // How these servers say "none".
            default: throw URLError(.badServerResponse)
            }
        }
        requests[url] = task
        defer { requests[url] = nil }
        return try await task.value
    }
}
