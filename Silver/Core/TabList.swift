import Foundation

struct VideoTab: Identifiable, Codable, Equatable {
    var id = UUID()
    var video: Video
    var time = 0.0
    var duration = 0.0

    /// Starts again from the beginning if the video was all but finished.
    var resumeTime: Double { duration > 0 && time > duration - 10 ? 0 : time }
}

/// The open tabs. While any are open, one of them is always current.
struct TabList: Codable, Equatable {
    private(set) var tabs: [VideoTab] = []
    private(set) var currentID: UUID?

    var current: VideoTab? { tabs.first { $0.id == currentID } }

    /// Switches to the video's tab, opening one beside the current if needed.
    mutating func open(_ video: Video) {
        if let tab = tabs.first(where: { $0.video.id == video.id }) {
            currentID = tab.id
        } else {
            add(video)
            currentID = tabs.first { $0.video.id == video.id }?.id
        }
    }

    /// Brings back a closed tab, position included, without switching to it.
    mutating func restore(_ tab: VideoTab, at index: Int) {
        guard !tabs.contains(where: { $0.video.id == tab.video.id }) else { return }
        tabs.insert(tab, at: min(max(index, 0), tabs.count))
        if currentID == nil { currentID = tab.id }
    }

    /// Takes the tabs as another device left them. If the current one is gone,
    /// its neighbour becomes current.
    mutating func arrange(_ new: [VideoTab]) {
        let index = currentIndex ?? 0
        tabs = new
        if !tabs.contains(where: { $0.id == currentID }) {
            currentID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    /// Plays a different video in the current tab.
    mutating func replace(_ video: Video) {
        tabs.removeAll { $0.video.id == video.id && $0.id != currentID }
        if let index = currentIndex {
            tabs[index].video = video
            tabs[index].time = 0
            tabs[index].duration = 0
        } else {
            add(video)
        }
    }

    /// Adds a tab beside the current one without switching to it.
    mutating func add(_ video: Video) {
        guard !tabs.contains(where: { $0.video.id == video.id }) else { return }
        let tab = VideoTab(video: video)
        tabs.insert(tab, at: currentIndex.map { $0 + 1 } ?? tabs.count)
        if currentID == nil { currentID = tab.id }
    }

    mutating func select(_ id: UUID) {
        if tabs.contains(where: { $0.id == id }) { currentID = id }
    }

    mutating func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if currentID == id {
            currentID = tabs.isEmpty ? nil : tabs[min(index, tabs.count - 1)].id
        }
    }

    /// Fills in what was not known when a video was opened from a link.
    mutating func describe(_ id: String, title: String?, channel: Channel?) {
        for index in tabs.indices where tabs[index].video.id == id && tabs[index].video.title.isEmpty {
            tabs[index].video.title = title ?? ""
            tabs[index].video.channel = channel
            tabs[index].video.channelName = channel?.name
        }
    }

    /// `destination` counts places before anything moves, as lists report it.
    mutating func move(from source: IndexSet, to destination: Int) {
        let moved = source.map { tabs[$0] }
        let before = tabs[..<destination].enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let after = tabs.enumerated().filter { $0.offset >= destination && !source.contains($0.offset) }
            .map(\.element)
        tabs = before + moved + after
    }

    mutating func closeAll() { self = TabList() }

    mutating func setProgress(time: Double, duration: Double) {
        guard let index = currentIndex else { return }
        tabs[index].time = time
        tabs[index].duration = duration
    }

    private var currentIndex: Int? { tabs.firstIndex { $0.id == currentID } }
}
