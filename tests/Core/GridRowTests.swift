import XCTest
@testable import SilverCore

final class GridRowTests: XCTestCase {
    /// Lower case is a video, P a playlist, C a channel and H a heading.
    private func rows(_ text: String, columns: Int) -> [String] {
        let items = text.enumerated().map { index, letter -> FeedItem in
            let id = "\(index)\(letter)"
            switch letter {
            case "P": return FeedItem(id: id, kind: .playlist(Playlist(id: id, title: id)))
            case "C": return FeedItem(id: id, kind: .channel(ChannelSummary(channel: Channel(id: id, name: id))))
            case "H": return FeedItem(id: id, kind: .heading(id, nil))
            default: return FeedItem(id: id, kind: .video(Video(id: id, title: id)))
            }
        }
        return GridRow.rows(items, columns: columns).map { $0.items.map { String($0.id.last!) }.joined() }
    }

    func testVideosLeaveNoGaps() {
        XCTAssertEqual(rows("Cabcd", columns: 2), ["C", "ab", "cd"])
        XCTAssertEqual(rows("abcPdef", columns: 3), ["abc", "P", "def"])
        XCTAssertEqual(rows("aPbcd", columns: 3), ["abc", "P", "d"])
        XCTAssertEqual(rows("PPaP", columns: 2), ["PP", "a", "P"])
    }

    func testHeadingsStartOver() {
        XCTAssertEqual(rows("HabcHd", columns: 2), ["H", "ab", "c", "H", "d"])
    }
}
