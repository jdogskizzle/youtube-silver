import Foundation

/// The videos of the playlist that a tab is playing, as far as they are loaded.
struct PlaylistQueue: Equatable {
    let playlist: Playlist
    var videos: [Video]
    /// Where the list goes on, if there is more of it.
    var continuation: String?

    func index(of id: String) -> Int? { videos.firstIndex { $0.id == id } }

    /// Whether more has to be loaded to know what comes after this video.
    func needsMore(for id: String) -> Bool {
        continuation != nil && next(after: id) == nil
    }

    /// Passes over videos that are not out yet.
    func next(after id: String) -> Video? {
        guard let index = index(of: id) else { return nil }
        return videos[(index + 1)...].first(where: isOut)
    }

    func previous(before id: String) -> Video? {
        guard let index = index(of: id) else { return nil }
        return videos[..<index].last(where: isOut)
    }

    /// Such as "3 of 24", or "3 of 100+" while the end is not loaded.
    func place(of id: String) -> String {
        let count = "\(videos.count)" + (continuation == nil ? "" : "+")
        return index(of: id).map { "\($0 + 1) of \(count)" } ?? "\(count) videos"
    }

    private func isOut(_ video: Video) -> Bool { video.isUpcoming != true }
}
