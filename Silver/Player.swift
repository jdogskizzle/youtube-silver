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
    @Published private(set) var isStarting = false
    /// The current tab is open but its video is not loaded yet.
    @Published private(set) var isParked: Bool
    @Published private(set) var error: String?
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
    /// Recently closed tabs, newest last.
    @Published private(set) var closed: [VideoTab] = []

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
    private var segments: [Segment] = []
    /// Segments already skipped or declined, so rewinding lets you watch them.
    private var finishedSegments = Set<String>()
    private var isMuted = false
    private var hasConsideredHighlight = false
    private var lastSave = Date.distantPast
    private static let tabsKey = "tabs"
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
        isParked = saved.current != nil
        page.onState = { [weak self] in self?.update($0) }
        page.onReset = { [weak self] in
            self?.saveProgress()
            self?.park()
        }
        // Likes and subscriptions belong to the account.
        page.onAccountChange = { [weak self] in self?.infoCache = [:] }
        settingsWatch = settings.$values.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .scan((settings.values, settings.values)) { ($0.1, $1) }
            .sink { [weak self] old, new in self?.settingsChanged(from: old, to: new) }
        #if os(iOS)
        watchApp()
        #endif
    }

    // MARK: Tabs

    /// Switches to the video's tab, opening a new one if it has none.
    func play(_ video: Video, at time: Double? = nil) {
        isExpanded = true
        if video.id == self.video?.id, !isParked, error == nil {
            if let time = time { seek(to: time) }
            return
        }
        saveProgress()
        list.open(video)
        if let time = time { list.setProgress(time: time, duration: 0) }
        start()
    }

    func playInCurrentTab(_ video: Video) {
        isExpanded = true
        list.replace(video)
        start()
    }

    func openInBackground(_ video: Video) {
        guard list.current != nil else { return play(video) }
        list.add(video)
        saveTabs()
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
        saveTabs()
    }

    func closeOthers(_ id: UUID) {
        let wasCurrent = id == list.currentID
        saveProgress()
        remember(list.tabs.filter { $0.id != id })
        list.tabs.map(\.id).filter { $0 != id }.forEach { list.close($0) }
        if !wasCurrent { stopAndPark() }
        saveTabs()
    }

    func close(_ id: UUID) {
        let wasCurrent = id == list.currentID
        if wasCurrent { saveProgress() }
        remember(list.tabs.filter { $0.id == id })
        list.close(id)
        if wasCurrent { stopAndPark() }
        saveTabs()
    }

    private func remember(_ tabs: [VideoTab]) { closed = (closed + tabs).suffix(20) }

    func reopenClosed() {
        guard let tab = closed.popLast() else { return }
        saveProgress()
        isExpanded = true
        list.restore(tab)
        start()
    }

    func closeAll() {
        saveProgress()
        remember(list.tabs)
        list.closeAll()
        stopAndPark()
        saveTabs()
    }

    func saveProgress() {
        let state = playback.state
        if !isParked, !isStarting, state.duration > 0 {
            list.setProgress(time: state.time, duration: state.duration)
        }
        saveTabs()
    }

    private func saveTabs() {
        lastSave = Date()
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: Self.tabsKey)
    }

    // MARK: Starting and stopping

    private func start() {
        guard let tab = list.current else { return }
        prepare(tab)
        isParked = false
        isStarting = true
        if let info = infoCache[tab.video.id] {
            list.describe(tab.video.id, title: info.title, channel: info.channel)
        }
        saveTabs()
        loadSegments(tab.video.id)
        startTask = Task {
            do {
                try await page.play(tab.video.id, at: tab.resumeTime)
                if Task.isCancelled { return }
                isStarting = false
                if volume < 1 { page.control("volume", volume) }
                considerHighlight()
                await loadCaptions()
                await loadQualities()
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                isStarting = false
                self.error = error.localizedDescription
                page.record(.error, detail: "Playback: \(error.localizedDescription)")
            }
        }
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
        playback.state = PlaybackState(time: tab?.time ?? 0, duration: tab?.duration ?? 0)
    }

    func loadInfo() async {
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
        let justPaused = state.isPaused && !playback.state.isPaused
        playback.state = state
        if justPaused || Date().timeIntervalSince(lastSave) > 5 { saveProgress() }
        if state.isEnded { finishedSegments = [] }
        if !state.isPaused { checkSegments(at: state.time) }
    }

    func togglePlay() {
        if isParked { return start() }
        page.control(playback.state.isPaused ? "play" : "pause")
        playback.state.isPaused.toggle() // Feels instant; the page confirms shortly after.
    }

    func seek(to time: Double) {
        let target = max(0, min(time, playback.state.duration))
        playback.state.time = target
        page.control("seek", target)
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
    }

    private var isPlaying: Bool { video != nil && !isParked && (isStarting || !playback.state.isPaused) }

    /// Picture in Picture can only start while the app is still on screen.
    private func willLeave() {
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
        endBackgroundTime()
        backgroundTime = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.endBackgroundTime() }
        }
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
