import Foundation

struct SyncDevice: Codable, Equatable {
    let id: String
    /// Such as "Mac".
    let name: String
}

/// One video as all devices know it. Closed ones are kept for a while, so that
/// closing reaches every device and can be undone.
struct SyncedTab: Codable, Equatable, Identifiable {
    /// How far it was watched. Whoever last started playing decides.
    struct Watch: Codable, Equatable {
        var time: Double
        var duration: Double
        var isPlaying = false
        var rate = 1.0
        /// When `device` took over. Later reports of an older session lose.
        var session: Date
        var changed: Date
        var device: SyncDevice

        /// Where it has got to by now, if it kept playing.
        func position(at now: Date) -> Double {
            guard isPlaying else { return time }
            let reached = time + max(0, now.timeIntervalSince(changed)) * rate
            return duration > 0 ? min(reached, duration) : reached
        }

        func isNewer(than other: Watch) -> Bool {
            (session, changed, device.id) > (other.session, other.changed, other.device.id)
        }
    }

    var video: Video
    var isOpen: Bool
    var openChanged: Date
    /// Which device opened or closed it.
    var openDevice: SyncDevice
    var order: Double
    var orderChanged: Date
    var watch: Watch
    /// The playlist it was opened from.
    var playlist: Playlist?

    var id: String { video.id }

    /// Gives the same result on every device, whichever version is whose.
    func merged(with other: SyncedTab) -> SyncedTab {
        var result = self
        let mine = (openChanged, isOpen ? 1 : 0, openDevice.id)
        let theirs = (other.openChanged, other.isOpen ? 1 : 0, other.openDevice.id)
        if theirs > mine {
            (result.isOpen, result.openChanged, result.openDevice) = (other.isOpen, other.openChanged, other.openDevice)
            result.playlist = other.playlist
        } else if theirs == mine, (other.playlist?.id ?? "") > (playlist?.id ?? "") {
            result.playlist = other.playlist // Older versions of the app drop it.
        }
        if (other.orderChanged, other.order) > (orderChanged, order) {
            (result.order, result.orderChanged) = (other.order, other.orderChanged)
        }
        if other.watch.isNewer(than: watch) { result.watch = other.watch }
        // A video opened from a link has no title at first.
        if (other.video.title.isEmpty ? 0 : 1, String(describing: other.video))
            > (video.title.isEmpty ? 0 : 1, String(describing: video)) { result.video = other.video }
        return result
    }
}

/// Keeps this device's tabs and everyone's shared version of them in step.
/// Knows nothing about where the shared version is stored.
struct TabSync: Codable, Equatable {
    /// What the player is doing with the current tab.
    enum Activity: Equatable {
        case idle, starting, paused
        case playing(rate: Double)
    }

    struct Outcome {
        var list: TabList
        /// Tabs that another device closed.
        var closed: [SyncedTab] = []
        /// Another device took over the video that is loaded here.
        var yields = false
        /// Another device went on to the next video of the current tab's playlist.
        var follows = false
    }

    static let keepsClosed: TimeInterval = 30 * 24 * 3600
    static let heartbeat: TimeInterval = 10

    let device: SyncDevice
    private(set) var tabs: [String: SyncedTab] = [:]
    /// Videos with changes that are not stored yet.
    private(set) var unsaved = Set<String>()
    private var hasRecorded = false

    init(device: SyncDevice) { self.device = device }

    var pending: [SyncedTab] { unsaved.compactMap { tabs[$0] } }

    /// Newest first.
    var recentlyClosed: [SyncedTab] {
        tabs.values.filter { !$0.isOpen }.sorted { ($0.openChanged, $0.id) > ($1.openChanged, $1.id) }
    }

    /// What another device is playing at the moment.
    func playingElsewhere(at now: Date) -> SyncedTab? {
        tabs.values
            .filter {
                $0.isOpen && $0.watch.isPlaying && $0.watch.device != device
                    && now.timeIntervalSince($0.watch.changed) < Self.heartbeat * 3
            }
            .max { $1.watch.isNewer(than: $0.watch) }
    }

    /// How far a video without a position of its own was watched before, as far
    /// as known here. YouTube's own answer may be newer.
    func lastPosition(of video: Video) -> Double {
        if let watch = tabs[video.id]?.watch, watch.time > 10 {
            return VideoTab(video: video, time: watch.time, duration: watch.duration).resumeTime
        }
        let length = video.seconds ?? 0
        let time = video.resumeTime ?? (video.progress ?? 0) * length
        return VideoTab(video: video, time: time, duration: length).resumeTime
    }

    // MARK: Changes made here

    mutating func record(_ list: TabList, activity: Activity, now: Date = Date()) {
        for tab in list.tabs {
            let id = tab.video.id
            var entry = tabs[id] ?? SyncedTab(
                video: tab.video, isOpen: false, openChanged: now, openDevice: device, order: 0,
                orderChanged: .distantPast,
                // Positions from before syncing have an unknown age, so any other wins.
                watch: .init(time: tab.time, duration: tab.duration,
                             session: hasRecorded ? now : .distantPast,
                             changed: hasRecorded ? now : .distantPast, device: device))
            if !entry.isOpen || entry.playlist != tab.playlist {
                (entry.isOpen, entry.openChanged, entry.openDevice) = (true, now, device)
                entry.playlist = tab.playlist
            }
            if entry.video.title.isEmpty, !tab.video.title.isEmpty { entry.video = tab.video }
            entry.watch = watch(
                entry.watch, tab, activity: id == list.current?.video.id ? activity : .idle, now: now)
            store(entry)
        }
        let open = Set(list.tabs.map(\.video.id))
        for var entry in tabs.values where entry.isOpen && !open.contains(entry.id) {
            (entry.isOpen, entry.openChanged, entry.openDevice) = (false, now, device)
            if entry.watch.device == device { entry.watch.isPlaying = false }
            store(entry)
        }
        recordOrder(list.tabs.map(\.video.id), now: now)
        hasRecorded = true
    }

    private func watch(
        _ old: SyncedTab.Watch, _ tab: VideoTab, activity: Activity, now: Date
    ) -> SyncedTab.Watch {
        let isMine = old.device == device
        var new = SyncedTab.Watch(
            time: tab.time, duration: tab.duration, session: old.session, changed: now, device: device)
        switch activity {
        case .starting: return old // The other device keeps playing until this one does.
        case .playing(let rate):
            new.isPlaying = true
            new.rate = rate
            if !isMine || !old.isPlaying {
                new.session = now
            } else if now.timeIntervalSince(old.changed) < Self.heartbeat, rate == old.rate,
                      abs(old.position(at: now) - tab.time) < 2 {
                return old // Others can work it out.
            }
        case .idle where !isMine: return old // Only the device that played it knows.
        case .idle, .paused:
            let stopped = isMine && old.isPlaying
            if !stopped, abs(old.time - tab.time) < 0.5 { return old }
            if !isMine { new.session = now }
        }
        return new
    }

    /// Moves as few tabs as possible, because each one moved has to be stored.
    private mutating func recordOrder(_ ids: [String], now: Date) {
        func key(_ id: String) -> (Double, String) { (tabs[id]!.order, id) }
        let placed = ids.indices.filter { tabs[ids[$0]]!.orderChanged > .distantPast }
        // The longest run that is already in order stays as it is.
        var runs: [Int: [Int]] = [:]
        for index in placed {
            let before = placed.filter { $0 < index && key(ids[$0]) < key(ids[index]) }
                .compactMap { runs[$0] }.max { $0.count < $1.count }
            runs[index] = (before ?? []) + [index]
        }
        let kept = Set(runs.values.max { $0.count < $1.count } ?? [])
        var previous: Double?
        for index in ids.indices {
            guard var entry = tabs[ids[index]] else { continue }
            if !kept.contains(index) {
                let next = ids.indices.first { $0 > index && kept.contains($0) }.map { tabs[ids[$0]]!.order }
                switch (previous, next) {
                case let (previous?, next?): entry.order = (previous + next) / 2
                case let (previous?, nil): entry.order = previous + 1
                case let (nil, next?): entry.order = next - 1
                case (nil, nil): entry.order = 0
                }
                entry.orderChanged = now
                store(entry)
            }
            previous = entry.order
        }
    }

    private mutating func store(_ entry: SyncedTab) {
        guard tabs[entry.id] != entry else { return }
        tabs[entry.id] = entry
        unsaved.insert(entry.id)
    }

    // MARK: Changes made elsewhere

    /// - Parameter isComplete: whether `changes` is everything there is.
    mutating func receive(
        _ changes: [SyncedTab], isComplete: Bool = false, list: TabList, activity: Activity, now: Date = Date()
    ) -> Outcome {
        var outcome = Outcome(list: list)
        var open = list.tabs
        var added: [VideoTab] = []
        let current = list.current?.video.id
        for change in changes {
            let old = tabs[change.id]
            var entry = old?.merged(with: change) ?? change
            let index = open.firstIndex { $0.video.id == change.id }
            let isLoaded = change.id == current && activity != .idle
            if !entry.isOpen, let index = index {
                if isLoaded, activity != .paused {
                    // What is playing here stays, whatever others close.
                    (entry.isOpen, entry.openChanged, entry.openDevice) = (true, now, device)
                } else {
                    open.remove(at: index)
                    outcome.closed.append(entry)
                }
            } else if entry.isOpen {
                if index == nil {
                    open.append(VideoTab(video: entry.video, playlist: entry.playlist))
                    added.append(open[open.count - 1])
                }
                let place = index ?? open.count - 1
                // A video that is starting here is about to take over.
                if index == nil || (entry.watch.device != device && !(isLoaded && activity == .starting)) {
                    open[place].time = entry.watch.time
                    open[place].duration = entry.watch.duration
                    if isLoaded, old?.watch != entry.watch { outcome.yields = true }
                }
                if open[place].video.title.isEmpty { open[place].video = entry.video }
                open[place].playlist = entry.playlist
            }
            tabs[entry.id] = entry
            if entry == change { unsaved.remove(entry.id) } else { unsaved.insert(entry.id) }
        }
        if isComplete {
            let known = Set(changes.map(\.id))
            for entry in tabs.values where !known.contains(entry.id) && !unsaved.contains(entry.id) {
                if entry.id != current || activity == .idle, isOld(entry, now: now) {
                    // Closed so long ago that the shared version was cleared.
                    tabs[entry.id] = nil
                    open.removeAll { $0.video.id == entry.id }
                } else {
                    unsaved.insert(entry.id)
                }
            }
        }
        open.sort { (tabs[$0.video.id]?.order ?? 0, $0.video.id) < (tabs[$1.video.id]?.order ?? 0, $1.video.id) }
        // A tab that went on in its playlist closes one video and opens another.
        func successor(of playlist: Playlist?) -> VideoTab? {
            playlist.flatMap { playlist in added.first { $0.playlist?.id == playlist.id } }
        }
        outcome.closed.removeAll { successor(of: $0.playlist) != nil }
        let isGone = !open.contains { $0.id == list.currentID }
        let next = isGone ? successor(of: list.current?.playlist) : nil
        outcome.follows = next != nil
        outcome.list.arrange(open, next: next?.id)
        return outcome
    }

    /// Notes what was stored, unless it has changed again since.
    mutating func saved(_ stored: [SyncedTab]) {
        for tab in stored where tabs[tab.id] == tab { unsaved.remove(tab.id) }
    }

    /// Forgets tabs closed long ago and returns which.
    mutating func clearOld(now: Date = Date()) -> [String] {
        let old = tabs.values.filter { !$0.isOpen && isOld($0, now: now) }.map(\.id)
        forget(old)
        return old
    }

    /// Forgets closed tabs that another device cleared.
    mutating func forget(_ ids: [String]) {
        for id in ids where tabs[id]?.isOpen == false {
            tabs[id] = nil
            unsaved.remove(id)
        }
    }

    private func isOld(_ entry: SyncedTab, now: Date) -> Bool {
        now.timeIntervalSince(max(entry.openChanged, entry.watch.changed)) > Self.keepsClosed
    }

    /// Where a closed tab belongs among the open ones.
    func place(of id: String, in list: TabList) -> Int {
        guard let order = tabs[id]?.order else { return list.tabs.count }
        return list.tabs.filter { (tabs[$0.video.id]?.order ?? 0) < order }.count
    }
}
