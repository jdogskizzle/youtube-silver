import Combine
import Foundation
#if os(iOS)
import UIKit
#endif

struct PlaybackState {
    var time = 0.0
    var duration = 0.0
    var isPaused = true
    var isBuffering = false
    var isEnded = false
    /// In Picture in Picture.
    var isFloating = false
    var rate = 1.0
    /// The picture's actual height, such as 720. Zero until known.
    var height = 0
    /// How often the page has loaded a video so far.
    var loads = 0
}

/// Kept apart from `Player` because it changes several times a second, and
/// only the controls should redraw that often.
@MainActor
final class Playback: ObservableObject {
    @Published var state = PlaybackState()
}

/// The message shown over the video about a segment.
struct SkipNotice: Equatable {
    enum Kind { case skipped, muted, offer, upcoming, highlight }
    let kind: Kind
    let segment: Segment
}

/// The open tabs and what is being watched. One web player is shared by all
/// tabs; switching saves the position and reopens the other video at its own.
@MainActor
final class Player: ObservableObject {
    @Published private(set) var list: TabList
    @Published private(set) var info: WatchInfo?
    /// The playlist that the current tab goes on with, once it is loaded.
    @Published private(set) var queue: PlaylistQueue?
    @Published private(set) var queueError: String?
    @Published private(set) var isStarting = false
    /// The current tab is open but its video is not loaded yet.
    @Published private(set) var isParked: Bool
    @Published private(set) var error: String?
    /// Set when the video was too slow to start: where to go on if it still does.
    private var lateStart: Double?
    private var positions = PositionGuard()
    @Published private(set) var qualities: [Quality] = []
    @Published private(set) var captionTracks: [CaptionTrack] = []
    @Published private(set) var captionLanguages: [CaptionLanguage] = []
    @Published private(set) var captionID: String?
    @Published private(set) var captionTranslation: CaptionLanguage?
    @Published private(set) var plan = SkipPlan.empty
    @Published private(set) var notice: SkipNotice?
    /// The quality picked for this video, if any. Zero is automatic.
    @Published private var chosenHeight: Int?
    @Published var isExpanded = false
    /// The tabs as all devices know them, including closed ones.
    @Published private(set) var sync: TabSync
    var recentlyClosed: [SyncedTab] { sync.recentlyClosed }
    /// Runs after any change to the tabs or the position made here.
    var onTabsSaved: () -> Void = {}

    let playback = Playback()
    var video: Video? { list.current?.video }
    var channel: Channel? { info?.channel ?? video?.channel }
    var targetHeight: Int { chosenHeight ?? settings.values.playback.resolution }

    private let page: YouTubePage
    private let settings: SettingsStore
    private let community: CommunityData
    private var startTask: Task<Void, Never>?
    private var segmentTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var skipTask: Task<Void, Never>?
    private var settingsWatch: AnyCancellable?
    #if os(iOS)
    private var appWatch: [AnyCancellable] = []
    /// Whether leaving the app, rather than a tap, started Picture in Picture.
    private var floatedByLeaving = false
    private var backgroundTime = UIBackgroundTaskIdentifier.invalid
    #endif
    private var loudness = 1.0
    private var infoCache: [String: WatchInfo] = [:]
    private var queues: [String: PlaylistQueue] = [:]
    private var queueTask: Task<Void, Never>?
    /// Videos that were next in the playlist but did not play, in a row.
    private var failuresInRow: Int?
    private var segments: [Segment] = []
    /// Segments already skipped or declined, so rewinding lets you watch them.
    private var finishedSegments = Set<String>()
    private var isMuted = false
    /// The button already shows the new state, but it is not saved yet.
    private var isUnreported = false
    private var hasConsideredHighlight = false
    private var lastSave = Date.distantPast
    private static let tabsKey = "tabs"
    private static let syncKey = "tabSync"
    private static let deviceKey = "deviceID"
    private static let volumeKey = "volume"

    /// From 0 to 1. The iPhone leaves this to its buttons.
    @Published var volume = UserDefaults.standard.object(forKey: volumeKey) as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(volume, forKey: Self.volumeKey)
            page.control("volume", volume)
        }
    }

    init(page: YouTubePage, settings: SettingsStore, community: CommunityData) {
        self.page = page
        self.settings = settings
        self.community = community
        let saved = UserDefaults.standard.data(forKey: Self.tabsKey)
            .flatMap { try? JSONDecoder().decode(TabList.self, from: $0) } ?? TabList()
        list = saved
        sync = Self.savedSync()
        isParked = saved.current != nil
        page.onState = { [weak self] in self?.update($0) }
        page.onReset = { [weak self] in
            self?.saveProgress()
            self?.park()
        }
        // Likes and subscriptions belong to the account.
        page.onAccountChange = { [weak self] in
            self?.infoCache = [:]
            self?.queues = [:]
        }
        settingsWatch = settings.$values.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .scan((settings.values, settings.values)) { ($0.1, $1) }
            .sink { [weak self] old, new in self?.settingsChanged(from: old, to: new) }
        #if os(iOS)
        watchApp()
        #endif
    }

    private static func savedSync() -> TabSync {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: syncKey), let saved = try? JSONDecoder().decode(TabSync.self, from: data) {
            return saved
        }
        let id = defaults.string(forKey: deviceKey) ?? UUID().uuidString
        defaults.set(id, forKey: deviceKey)
        return TabSync(device: SyncDevice(id: id, name: Platform.deviceName))
    }

    // MARK: Tabs

    /// Switches to the video's tab, opening a new one if it has none.
    /// - Parameter playlist: what the tab goes on with. Nil keeps what it had.
    func play(_ video: Video, at time: Double? = nil, in playlist: Playlist? = nil) {
        isExpanded = true
        if let playlist = playlist { queues[playlist.id] = nil } // It may have changed since.
        if video.id == self.video?.id, !isParked, error == nil {
            if let time = time { seek(to: time) }
            if playlist != nil {
                list.open(video, in: playlist?.bare)
                saveProgress()
                loadQueue()
            }
            return
        }
        saveProgress()
        list.open(video, in: playlist?.bare)
        if let time = time { list.setProgress(time: time, duration: 0) }
        start(catchesUp: time == nil)
    }

    func playInCurrentTab(_ video: Video, in playlist: Playlist? = nil) {
        isExpanded = true
        saveProgress()
        list.replace(video, in: playlist?.bare)
        start()
    }

    func openInBackground(_ video: Video, in playlist: Playlist? = nil) {
        guard list.current != nil else { return play(video, in: playlist) }
        list.add(video, in: playlist?.bare)
        saveProgress()
        page.show("Opened in a background tab")
    }

    func select(_ id: UUID) {
        isExpanded = true
        if id == list.currentID {
            if isParked { start() }
            return
        }
        saveProgress()
        list.select(id)
        start()
    }

    /// Switches to the tab that many places along, going round at the ends.
    func selectTab(offset: Int) {
        let tabs = list.tabs
        guard let index = tabs.firstIndex(where: { $0.id == list.currentID }) else { return }
        select(tabs[(index + offset + tabs.count) % tabs.count].id)
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        list.move(from: source, to: destination)
        saveProgress()
    }

    func closeOthers(_ id: UUID) {
        closeTabs { $0.id != id }
    }

    func close(_ id: UUID) {
        closeTabs { $0.id == id }
    }

    func closeAll() { closeTabs { _ in true } }

    private func closeTabs(where isClosing: (VideoTab) -> Bool) {
        saveProgress()
        let closing = list.tabs.filter(isClosing)
        guard !closing.isEmpty else { return }
        let current = list.current
        let resumes = closing.contains { $0.id == current?.id } && isPlaying ? current?.video.id : nil
        closing.forEach { list.close($0.id) }
        if list.currentID != current?.id { stopAndPark() }
        saveProgress()
        offerUndo(closing.count == 1 ? "Video closed" : "\(closing.count) videos closed",
                  of: closing.map(\.video.id), resuming: resumes)
    }

    private func offerUndo(_ message: String, of ids: [String], resuming: String? = nil) {
        page.show(message) { [weak self] in
            guard let self = self else { return }
            self.reopen(ids)
            if let tab = self.list.tabs.first(where: { $0.video.id == resuming }) { self.select(tab.id) }
        }
    }

    /// Puts closed tabs back where they were, without playing them.
    private func reopen(_ ids: [String]) {
        let wasEmpty = list.current == nil
        saveProgress()
        for id in ids {
            guard let tab = sync.tabs[id] else { continue }
            list.restore(VideoTab(video: tab.video, time: tab.watch.time, duration: tab.watch.duration,
                                  playlist: tab.playlist),
                         at: sync.place(of: id, in: list))
        }
        if wasEmpty { park() }
        saveProgress()
    }

    /// Reopens and plays the given closed tab, or else the last one closed.
    func reopenClosed(_ id: String? = nil) {
        guard let id = id ?? recentlyClosed.first?.id else { return }
        reopen([id])
        if let tab = list.tabs.first(where: { $0.video.id == id }) { select(tab.id) }
    }

    /// Stores the tabs, and how far the current one has got.
    func saveProgress() {
        noteProgress()
        lastSave = Date()
        sync.record(list, activity: activity)
        store()
        onTabsSaved()
    }

    private func noteProgress() {
        let state = playback.state
        if !isParked, !isStarting, state.duration > 0 {
            list.setProgress(time: state.time, duration: state.duration)
        }
    }

    private func store() {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: Self.tabsKey)
        UserDefaults.standard.set(try? JSONEncoder().encode(sync), forKey: Self.syncKey)
    }

    // MARK: Other devices

    var isPlaying: Bool { video != nil && !isParked && (isStarting || !playback.state.isPaused) }

    private var activity: TabSync.Activity {
        if isParked || video == nil { return .idle }
        if isStarting { return .starting }
        return playback.state.isPaused || playback.state.isEnded ? .paused : .playing(rate: playback.state.rate)
    }

    func receive(_ news: TabNews) {
        noteProgress()
        let current = list.currentID
        let outcome = sync.receive(news.tabs, isComplete: news.isComplete, list: list, activity: activity)
        sync.forget(news.deleted)
        if outcome.list != list { list = outcome.list }
        if outcome.yields {
            let device = list.current.flatMap { sync.tabs[$0.video.id] }?.watch.device.name
            page.record(.position, detail: "\(device ?? "another device") took over at \(Int(list.current?.time ?? 0)), "
                + "here \(Int(playback.state.time))")
            stopAndPark()
            page.show("Continuing on your \(device ?? "other device")")
        } else if list.currentID != current {
            if current == nil { park() } else { stopAndPark() }
            if !outcome.follows { isExpanded = false }
        } else if isParked, let tab = list.current, playback.state.time != tab.time {
            if tab.time < 5, playback.state.time > 10 {
                let device = sync.tabs[tab.video.id]?.watch.device.name ?? "another device"
                page.record(.position, detail: "\(device) went from \(Int(playback.state.time)) to \(Int(tab.time))")
            }
            playback.state.time = tab.time
            playback.state.duration = tab.duration
        }
        if let first = outcome.closed.first {
            let count = outcome.closed.count
            offerUndo("\(count == 1 ? "Video" : "\(count) videos") closed on your \(first.openDevice.name)",
                      of: outcome.closed.map(\.id))
        }
        if !news.tabs.isEmpty || !news.deleted.isEmpty { store() }
    }

    func stored(_ tabs: [SyncedTab]) {
        sync.saved(tabs)
        store()
    }

    func clearOldTabs() -> [String] { sync.clearOld() }

    /// Leaves the video paused where it is, for the next device to pick up.
    func stopForGood() {
        page.control("pause")
        playback.state.isPaused = true
        saveProgress()
    }

    // MARK: Playlists

    /// What plays before and after this, if the tab goes through a playlist.
    var next: Video? { video.flatMap { queue?.next(after: $0.id) } }
    var previous: Video? { video.flatMap { queue?.previous(before: $0.id) } }

    /// Plays another video of the playlist in the same tab.
    func go(to video: Video) {
        failuresInRow = nil
        move(to: video)
    }

    private func move(to video: Video) {
        guard let tab = list.current, tab.video.id != video.id else { return }
        saveProgress()
        list.replace(video, in: tab.playlist)
        start()
    }

    /// Goes on with the next video once this one is over, or cannot be played.
    private func advance() {
        guard let tab = list.current, let playlist = tab.playlist else { return }
        #if os(iOS)
        // Between two videos nothing plays, which would put the app to sleep.
        let isAway = UIApplication.shared.applicationState == .background
        if isAway {
            requestBackgroundTime()
            page.controlNow("stay", 12_000)
        }
        #endif
        queueTask?.cancel()
        queueTask = Task {
            let found = try? await loadedQueue(playlist, upTo: tab.video.id)
            if !Task.isCancelled, list.current?.video.id == tab.video.id, playback.state.isEnded || error != nil,
               let next = found?.next(after: tab.video.id) {
                move(to: next)
                await startTask?.value
            } else if !Task.isCancelled {
                failuresInRow = nil
            }
            #if os(iOS)
            if isAway { endBackgroundTime() }
            #endif
        }
    }

    private func loadQueue() {
        queueTask?.cancel()
        queueError = nil
        guard let tab = list.current, let playlist = tab.playlist else { return queue = nil }
        queue = queues[playlist.id]
        if let queue = queue, !queue.needsMore(for: tab.video.id) { return }
        queueTask = Task {
            do {
                let found = try await loadedQueue(playlist, upTo: tab.video.id)
                if !Task.isCancelled { queue = found }
            } catch {
                if Task.isCancelled { return }
                queueError = error.localizedDescription
                page.record(.error, detail: "Playlist: \(error.localizedDescription)")
            }
        }
    }

    /// Loads the playlist far enough to tell what comes after the video.
    private func loadedQueue(_ playlist: Playlist, upTo id: String) async throws -> PlaylistQueue {
        var queue: PlaylistQueue
        if let known = queues[playlist.id] {
            queue = known
        } else {
            let first = try await page.feed(.playlist(playlist.id))
            let title = playlist.title.isEmpty ? first.title ?? "Playlist" : playlist.title
            queue = PlaylistQueue(playlist: Playlist(id: playlist.id, title: title), videos: first.videos,
                                  continuation: first.continuation)
        }
        for _ in 0..<50 where queue.needsMore(for: id) { queue = try await extended(queue) }
        queues[playlist.id] = queue
        return queue
    }

    private func extended(_ queue: PlaylistQueue) async throws -> PlaylistQueue {
        guard let token = queue.continuation else { return queue }
        let source = FeedSource.playlist(queue.playlist.id)
        let more = try await Paging.more(after: token, known: queue.videos) { [page] in
            let result = try await page.feed(source, continuation: $0)
            return (result.videos, result.continuation)
        }
        return PlaylistQueue(playlist: queue.playlist, videos: queue.videos + more.items,
                             continuation: more.continuation)
    }

    func loadMoreOfQueue() async throws {
        guard let old = queue else { return }
        let longer = try await extended(old)
        guard queue == old else { return }
        queues[old.playlist.id] = longer
        queue = longer
    }

    // MARK: Starting and stopping

    /// - Parameter catchesUp: whether to start where another device that is
    ///   playing this video has got to by now.
    private func start(catchesUp: Bool = true) {
        if catchesUp, let id = video?.id, let other = sync.playingElsewhere(at: Date()), other.id == id {
            list.setProgress(time: other.watch.position(at: Date()), duration: other.watch.duration)
        }
        guard let tab = list.current else { return }
        // Read before saving, which notes that this video starts at zero.
        let last = tab.time > 0 ? 0 : sync.lastPosition(of: tab.video)
        prepare(tab)
        isParked = false
        isStarting = true
        if let info = infoCache[tab.video.id] {
            list.describe(tab.video.id, title: info.title, channel: info.channel)
        }
        saveProgress()
        loadSegments(tab.video.id)
        startTask = Task {
            do {
                let time = try await page.play(tab.video.id, at: tab.resumeTime, orElse: last)
                if Task.isCancelled { return }
                playback.state.time = time
                await finishStarting()
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                isStarting = false
                self.error = error.localizedDescription
                page.record(.error, detail: "Playback: \(error.localizedDescription)")
                if (error as? PageError)?.mayStillStart == true {
                    lateStart = tab.resumeTime > 0 ? tab.resumeTime : last
                } else if let failures = failuresInRow, failures < 2 {
                    // Passes over a few removed or private videos, but not a whole
                    // playlist, in case YouTube refuses them all.
                    failuresInRow = failures + 1
                    advance()
                }
            }
        }
    }

    private func finishStarting() async {
        isStarting = false
        failuresInRow = nil
        if volume < 1 { page.control("volume", volume) }
        considerHighlight()
        await loadCaptions()
        await loadQualities()
    }

    /// The video plays after all, though it took too long and shows an error.
    private func recover(at time: Double) {
        guard let last = lateStart else { return }
        lateStart = nil
        error = nil
        page.record(.started, detail: "late, at \(Int(time))")
        if last > 10, time < 5 { seek(to: last) }
        startTask = Task { await finishStarting() }
    }

    private func stopAndPark() {
        page.stop()
        park()
    }

    private func park() {
        prepare(list.current)
        isStarting = false
        isParked = list.current != nil
        if list.current == nil { isExpanded = false }
    }

    private func prepare(_ tab: VideoTab?) {
        [startTask, segmentTask, skipTask, noticeTask].forEach { $0?.cancel() }
        error = nil
        lateStart = nil
        positions = PositionGuard()
        qualities = []
        chosenHeight = nil
        captionTracks = []
        captionLanguages = []
        captionID = nil
        captionTranslation = nil
        segments = []
        plan = .empty
        finishedSegments = []
        hasConsideredHighlight = false
        notice = nil
        if isMuted { setMuted(false) }
        info = tab.flatMap { infoCache[$0.video.id] }
        loadQueue()
        playback.state = PlaybackState(time: tab?.time ?? 0, duration: tab?.duration ?? 0)
    }

    func loadInfo() async {
        // Nothing loads for the tab that was open last until it is looked at.
        if list.current?.playlist != nil, queue == nil { loadQueue() }
        guard let id = video?.id, infoCache[id] == nil else { return }
        do {
            let loaded = try await page.watchInfo(id)
            infoCache[id] = loaded
            list.describe(id, title: loaded.title, channel: loaded.channel)
            if video?.id == id {
                info = loaded
                updatePlan(settings.values) // The channel may only now be known.
            }
        } catch {
            if !Task.isCancelled {
                page.record(.error, detail: "Details: \(error.localizedDescription)")
            }
        }
    }

    func loadMoreRelated() async throws {
        guard let id = video?.id, let info = infoCache[id], let token = info.relatedToken else { return }
        let more = try await Paging.more(after: token, known: info.related) { [page] in
            let result = try await page.moreRelated($0)
            return (result.videos, result.continuation)
        }
        guard infoCache[id]?.relatedToken == token else { return }
        change(id) {
            $0.related += more.items
            $0.relatedToken = more.continuation
        }
    }

    private func settingsChanged(from old: AppSettings, to new: AppSettings) {
        if old.sponsorBlock != new.sponsorBlock { updatePlan(new) }
        if old.playback != new.playback {
            chosenHeight = nil
            Task { await applyQuality() }
        }
        if old.captions != new.captions, !isParked, !isStarting {
            Task { await applyCaptionStyle() }
        }
    }

    // MARK: Controls

    private func update(_ state: PlaybackState) {
        guard video != nil, !isStarting, !isParked else { return }
        // A video that did not start is at zero, which is not how far it was watched.
        if error != nil {
            guard lateStart != nil, !state.isPaused, !state.isBuffering, state.time > 0 else { return }
            playback.state = state
            return recover(at: state.time)
        }
        var state = state
        let verdict = positions.check(time: state.time, isWaiting: state.isPaused || state.isBuffering, loads: state.loads,
                                      last: playback.state.time, duration: playback.state.duration)
        switch verdict {
        case .fine: break
        case .hold(let place), .seek(let place):
            if case .seek = verdict {
                page.control("seek", place)
                page.record(.position, detail: "loaded again at \(Int(state.time)), back to \(Int(place))")
            }
            state.time = place
            if state.duration <= 0 { state.duration = playback.state.duration }
        }
        let hasEnded = state.isEnded && !playback.state.isEnded
        let hasSwitched = state.isPaused != playback.state.isPaused || isUnreported
        isUnreported = false
        playback.state = state
        if hasSwitched || Date().timeIntervalSince(lastSave) > 5 { saveProgress() }
        if state.isEnded { finishedSegments = [] }
        if !state.isPaused { checkSegments(at: state.time) }
        if hasEnded {
            failuresInRow = 0
            advance()
        }
    }

    func togglePlay() {
        if isParked { return start() }
        page.control(playback.state.isPaused ? "play" : "pause")
        isUnreported = true
        playback.state.isPaused.toggle() // Feels instant; the page confirms shortly after.
    }

    func seek(to time: Double) {
        let target = max(0, min(time, playback.state.duration))
        playback.state.time = target
        positions.moved()
        page.control("seek", target)
    }

    /// - Parameter direction: 1 for forward and -1 for back.
    func skip(_ direction: Double) {
        seek(to: playback.state.time + direction * Double(settings.values.playback.skipSeconds))
    }

    func toggleCaptions() {
        setCaptions(captionID == nil ? captionTracks.first?.id : nil)
    }

    /// Turning the sound back on returns to the volume it had.
    func toggleMute() {
        if volume > 0 { loudness = volume }
        volume = volume > 0 ? 0 : loudness
    }

    func setRate(_ rate: Double) {
        playback.state.rate = rate
        page.control("rate", rate)
    }

    // MARK: Leaving the app

    #if os(iOS)
    private func watchApp() {
        func on(_ name: Notification.Name, _ action: @escaping (Player) -> Void) {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in if let self = self { action(self) } }
                .store(in: &appWatch)
        }
        on(UIApplication.willResignActiveNotification) { $0.willLeave() }
        on(UIApplication.didEnterBackgroundNotification) { $0.didLeave() }
        on(UIApplication.didBecomeActiveNotification) { $0.didReturn() }
        on(UIApplication.willEnterForegroundNotification) { $0.page.control("measure", 0) }
        // Comes before the system pauses the video, unlike the application's.
        on(UIScene.didEnterBackgroundNotification) { $0.keepPlaying() }
    }

    /// Has the page play on by itself the moment the system pauses it. Asking
    /// later takes a second or two, as the app is busy while it leaves.
    private func keepPlaying() {
        if settings.values.playback.whenLeaving != .pause, isPlaying { page.controlNow("stay") }
    }

    /// Picture in Picture can only start while the app is still on screen.
    private func willLeave() {
        if isPlaying, !isStarting { page.control("measure", 1) }
        guard settings.values.playback.whenLeaving == .pictureInPicture, isPlaying, !isStarting,
              !playback.state.isFloating else { return }
        floatedByLeaving = true
        page.control("float", 1)
    }

    /// The system pauses web video once the app is out of sight, a moment after
    /// this. Playing it again straight away is allowed and keeps the sound on.
    private func didLeave() {
        saveProgress()
        guard settings.values.playback.whenLeaving != .pause, isPlaying else { return }
        requestBackgroundTime()
        Task {
            for _ in 0..<12 {
                // Back in the app, pausing is up to the person again.
                guard UIApplication.shared.applicationState == .background, !isParked,
                      !playback.state.isEnded else { break }
                page.control("play")
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            page.record(.background, detail: playback.state.isPaused ? "stopped" : "playing")
            endBackgroundTime()
        }
    }

    private func didReturn() {
        if floatedByLeaving { page.control("float", 0) }
        floatedByLeaving = false
    }

    private func requestBackgroundTime() {
        endBackgroundTime()
        backgroundTime = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.endBackgroundTime() }
        }
    }

    private func endBackgroundTime() {
        guard backgroundTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTime)
        backgroundTime = .invalid
    }
    #endif

    func toggleFloating() { page.control("float", playback.state.isFloating ? 0 : 1) }

    // MARK: Votes and subscribing

    /// Shows the change at once and takes it back if YouTube refuses it.
    func rate(_ status: LikeStatus) {
        guard let id = video?.id, let old = infoCache[id]?.likeStatus, old != status else { return }
        change(id) { $0.likeStatus = status }
        Task {
            do { try await page.rate(id, status) } catch {
                change(id) { $0.likeStatus = old }
                page.show("Not saved. \(error.localizedDescription)")
            }
        }
    }

    func saveToWatchLater(_ video: Video) {
        Task {
            do {
                try await page.setSaved(true, video.id, in: Playlist.watchLater.id)
                page.show("Saved to Watch later")
            } catch {
                page.show("Not saved. \(error.localizedDescription)")
            }
        }
    }

    func setSubscribed(_ subscribed: Bool, to channel: Channel) {
        guard let id = video?.id else { return }
        change(id) { $0.isSubscribed = subscribed }
        Task {
            do { try await page.setSubscribed(subscribed, to: channel.id) } catch {
                change(id) { $0.isSubscribed = !subscribed }
                page.show("Not saved. \(error.localizedDescription)")
            }
        }
    }

    private func change(_ id: String, _ edit: (inout WatchInfo) -> Void) {
        guard var changed = infoCache[id] else { return }
        edit(&changed)
        infoCache[id] = changed
        if video?.id == id { info = changed }
    }

    // MARK: SponsorBlock

    private func loadSegments(_ id: String) {
        guard settings.values.sponsorBlock.isEnabled else { return }
        let server = settings.values.sponsorBlock.server
        segmentTask = Task {
            do {
                let found = try await community.segments(for: id, server: server)
                if Task.isCancelled { return }
                segments = found
                updatePlan(settings.values)
                considerHighlight()
                page.record(.segmentsLoaded, detail: "\(found.count) for \(id)")
            } catch {
                if !Task.isCancelled {
                    page.record(.error, detail: "SponsorBlock: \(error.localizedDescription)")
                }
            }
        }
    }

    private func updatePlan(_ values: AppSettings) {
        plan = SkipPlan(segments, settings: values.sponsorBlock, channelID: channel?.id)
    }

    private func checkSegments(at time: Double) {
        let muted = plan.mute(at: time, except: finishedSegments)
        if (muted != nil) != isMuted {
            setMuted(muted != nil)
            if let muted = muted { show(.muted, muted) }
        }
        if let (segment, end) = plan.skip(at: time, except: finishedSegments) {
            return skip(segment, to: end)
        }
        if let offer = plan.offer(at: time) {
            if !finishedSegments.contains(offer.id), notice?.segment.id != offer.id { show(.offer, offer) }
        } else if notice?.kind == .offer {
            notice = nil
        }

        skipTask?.cancel()
        guard let next = plan.upcoming(after: time, except: finishedSegments) else { return }
        let wait = (next.start - time) / max(playback.state.rate, 0.1)
        if settings.values.sponsorBlock.showsUpcomingNotice, wait < 4, notice == nil { show(.upcoming, next) }
        // The page reports only four times a second; time the skip exactly.
        if wait < 0.5 {
            skipTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if !Task.isCancelled, !playback.state.isPaused { checkSegments(at: next.start) }
            }
        }
    }

    private func skip(_ segment: Segment, to end: Double) {
        // Everything passed over counts as done, or undoing would skip again.
        finishedSegments.formUnion(plan.segments.filter {
            $0.action == .skip && $0.start < end && $0.end > segment.start
        }.map(\.id))
        seek(to: end)
        let options = settings.values.sponsorBlock
        if options.playsSound { Platform.playSkipSound() }
        if options.countsSkips { community.countSkip(of: segment, server: options.server) }
        page.record(.segmentSkipped, detail: segment.title)
        show(.skipped, segment)
    }

    private func considerHighlight() {
        guard !hasConsideredHighlight, !isStarting, !isParked, let highlight = plan.highlight else { return }
        hasConsideredHighlight = true
        // Only when starting fresh, not when returning to a position.
        guard playback.state.time < 10, highlight.start > playback.state.time else { return }
        if plan.skipsToHighlight { seek(to: highlight.start); show(.skipped, highlight) }
        else if plan.offersHighlight { show(.highlight, highlight) }
    }

    /// Does what the notice's button says.
    func acceptNotice() {
        guard let notice = notice else { return }
        self.notice = nil
        switch notice.kind {
        case .skipped:
            seek(to: notice.segment.action == .poi ? 0 : notice.segment.start)
        case .muted, .upcoming:
            finishedSegments.insert(notice.segment.id)
            if isMuted { setMuted(false) }
        case .offer: skip(notice.segment, to: notice.segment.end)
        case .highlight: seek(to: notice.segment.start)
        }
    }

    func dismissNotice() {
        if notice?.kind == .offer, let id = notice?.segment.id { finishedSegments.insert(id) }
        notice = nil
    }

    private func show(_ kind: SkipNotice.Kind, _ segment: Segment) {
        noticeTask?.cancel()
        let options = settings.values.sponsorBlock
        if !options.showsNotice, kind == .skipped || kind == .muted {
            notice = nil
            return
        }
        notice = SkipNotice(kind: kind, segment: segment)
        if kind == .offer { return } // Stays for as long as the segment does.
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(max(options.noticeDuration, 1) * 1_000_000_000))
            if !Task.isCancelled { notice = nil }
        }
    }

    private func setMuted(_ muted: Bool) {
        isMuted = muted
        page.control("mute", muted ? 1 : 0)
    }

    // MARK: Quality

    /// Applies to this video only. The default is in Settings.
    func setHeight(_ height: Int) {
        chosenHeight = height
        Task { await applyQuality() }
    }

    private func loadQualities() async {
        // The player can take a moment to list them after it starts.
        for attempt in 0..<5 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            let options = await page.qualities()
            if Task.isCancelled { return }
            qualities = options
            if !options.isEmpty { break }
        }
        await applyQuality()
        await page.recordQuality()
    }

    private func applyQuality() async {
        guard !qualities.isEmpty else { return }
        let choice = targetHeight > 0 ? Quality.best(for: targetHeight, in: qualities) : nil
        await page.setQuality(choice?.id ?? "auto")
    }

    // MARK: Captions

    private func loadCaptions() async {
        let (tracks, languages) = await page.captions()
        if Task.isCancelled { return }
        captionTracks = tracks
        captionLanguages = languages
        guard !tracks.isEmpty else { return }
        let options = settings.values.captions
        let phone = Locale.preferredLanguages.first ?? "en"
        if options.isOn,
           let choice = CaptionTrack.preferred(in: tracks, settings: options, phoneLanguage: phone) {
            let language = choice.translation.flatMap { code in
                languages.first { $0.id == code } ?? languages.first { $0.id == code.prefix(2) }
            }
            await applyCaptions(choice.track.id, language)
        } else {
            await applyCaptions(nil, nil)
        }
    }

    /// Whether captions are on is remembered for later videos.
    func setCaptions(_ id: String?, translation: CaptionLanguage? = nil) {
        settings.values.captions.isOn = id != nil
        Task { await applyCaptions(id, translation) }
    }

    private func applyCaptions(_ id: String?, _ translation: CaptionLanguage?) async {
        captionID = id
        captionTranslation = translation
        let worked = await page.setCaptions(id, translation: translation)
        if id != nil {
            await applyCaptionStyle()
            page.record(.captions, detail: "\(id ?? "")\(worked ? "" : ", player not ready")")
        }
    }

    private func applyCaptionStyle() async {
        await page.setCaptionStyle(settings.values.captions)
    }
}
