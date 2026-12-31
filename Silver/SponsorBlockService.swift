import CryptoKit
import Foundation

struct SponsorSegment: Decodable {
    let UUID: String
    let category: String
    let segment: [Double]
}

struct SponsorBlockService {
    private struct Video: Decodable {
        let videoID: String
        let segments: [SponsorSegment]
    }

    var categories = ["sponsor"]

    /// Sends only the first four characters of the video ID's hash, so the
    /// server never learns exactly which video is being watched.
    func segments(for videoID: String) async throws -> [SponsorSegment] {
        let hash = SHA256.hash(data: Data(videoID.utf8))
            .map { String(format: "%02x", $0) }.joined()
        var url = URLComponents(
            string: "https://sponsor.ajay.app/api/skipSegments/\(hash.prefix(4))")!
        url.queryItems = categories.map { URLQueryItem(name: "category", value: $0) }
            + [URLQueryItem(name: "actionType", value: "skip")]

        let (data, response) = try await URLSession.shared.data(from: url.url!)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return [] } // The API's way of saying "none".
        guard status == 200 else { throw URLError(.badServerResponse) }

        return try JSONDecoder().decode([Video].self, from: data)
            .filter { $0.videoID == videoID }
            .flatMap(\.segments)
            .filter { $0.segment.count == 2 }
    }
}
