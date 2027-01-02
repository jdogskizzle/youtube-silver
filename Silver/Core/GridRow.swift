import Foundation

/// A heading, or as many items of one kind as fit next to each other.
struct GridRow: Identifiable, Equatable {
    let id: String
    var items: [FeedItem]

    /// Channels and playlists are far lower than videos, so they get rows of
    /// their own. The videos after them fill up the row before, leaving no gaps.
    static func rows(_ items: [FeedItem], columns: Int) -> [GridRow] {
        var rows: [GridRow] = []
        /// The row that each kind goes on in.
        var open: [Int: Int] = [:]
        for item in items {
            let kind: Int
            switch item.kind {
            case .heading:
                open = [:]
                rows.append(GridRow(id: item.id, items: [item]))
                continue
            case .video: kind = 0
            case .playlist: kind = 1
            case .channel: kind = 2
            }
            if let index = open[kind], rows[index].items.count < columns {
                rows[index].items.append(item)
            } else {
                open[kind] = rows.count
                rows.append(GridRow(id: item.id, items: [item]))
            }
        }
        return rows
    }
}
