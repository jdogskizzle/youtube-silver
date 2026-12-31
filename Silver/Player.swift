import Foundation

struct PlaybackState {
    var time = 0.0
    var duration = 0.0
    var isPaused = true
    var isBuffering = false
    var isEnded = false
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
    /// Nil means automatic.
    @Published private(set) var preferredHeight: Int?
    @Published var isExpanded = false

    let playback = Playback()
    var video: Video? { list.current?.video }

    private let page: YouTubePage
    private var startTask: Task<Void, Never>?
    private var infoCache: [String: WatchInfo] = [:]
    private var lastSave = Date.distantPast
    private static let tabsKey = "tabs"
    private static let heightKey = "preferredHeight"

    init(page: YouTubePage) {
        self.page = page
        let saved = UserDefaults.standard.data(forKey: Self.tabsKey)
            .flatMap { try? JSONDecoder().decode(TabList.self, from: $0) } ?? TabList()
        list = saved
        isParked = saved.current != nil
        preferredHeight = UserDefaults.standard.object(forKey: Self.heightKey) as? Int
        page.onState = { [weak self] in self?.update($0) }
        page.onReset = { [weak self] in
            self?.saveProgress()
            self?.park()
        }
    }

    // MARK: Tabs

    /// Plays in the current tab.
    func play(_ video: Video) {
        isExpanded = true
        if video.id == self.video?.id {
            if isParked || error != nil { start() }
            return
        }
        list.open(video)
        start()
    }

    func openInNewTab(_ video: Video) {
        guard list.current != nil else { return play(video) }
        list.add(video)
        saveTabs()
        page.show("Opened in a new tab")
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

    func close(_ id: UUID) {
        let wasCurrent = id == list.currentID
        list.close(id)
        if wasCurrent { stopAndPark() }
        saveTabs()
    }

    func closeAll() {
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
        saveTabs()
        startTask = Task {
            do {
                try await page.play(tab.video.id, at: tab.resumeTime)
                if Task.isCancelled { return }
                isStarting = false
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
        startTask?.cancel()
        error = nil
        qualities = []
        info = tab.flatMap { infoCache[$0.video.id] }
        playback.state = PlaybackState(time: tab?.time ?? 0, duration: tab?.duration ?? 0)
    }

    func loadInfo() async {
        guard let id = video?.id, infoCache[id] == nil else { return }
        do {
            let loaded = try await page.watchInfo(id)
            infoCache[id] = loaded
            if video?.id == id { info = loaded }
        } catch {
            if !Task.isCancelled {
                page.record(.error, detail: "Details: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Controls

    private func update(_ state: PlaybackState) {
        guard video != nil, !isStarting, !isParked else { return }
        let justPaused = state.isPaused && !playback.state.isPaused
        playback.state = state
        if justPaused || Date().timeIntervalSince(lastSave) > 5 { saveProgress() }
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

    func setRate(_ rate: Double) {
        playback.state.rate = rate
        page.control("rate", rate)
    }

    // MARK: Quality

    /// Remembered, and applied to every video from now on.
    func setPreferredHeight(_ height: Int?) {
        preferredHeight = height
        UserDefaults.standard.set(height, forKey: Self.heightKey)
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
        if preferredHeight != nil { await applyQuality() }
        await page.recordQuality()
    }

    private func applyQuality() async {
        guard !qualities.isEmpty else { return }
        let choice = preferredHeight.flatMap { Quality.best(for: $0, in: qualities) }
        await page.setQuality(choice?.id ?? "auto")
    }
}
