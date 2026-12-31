import Foundation

struct PlaybackState {
    var time = 0.0
    var duration = 0.0
    var isPaused = true
    var isBuffering = true
    var isEnded = false
    var rate = 1.0
}

/// What is being watched, and the native controls' view of it.
@MainActor
final class Player: ObservableObject {
    @Published private(set) var video: Video?
    @Published private(set) var info: WatchInfo?
    @Published private(set) var state = PlaybackState()
    @Published private(set) var isStarting = false
    @Published private(set) var error: String?
    @Published var isExpanded = false

    private let page: YouTubePage
    private var tasks: [Task<Void, Never>] = []

    init(page: YouTubePage) {
        self.page = page
        page.onState = { [weak self] state in
            guard let self = self, self.video != nil, !self.isStarting else { return }
            self.state = state
        }
        page.onReset = { [weak self] in self?.clear() }
    }

    func play(_ video: Video) {
        isExpanded = true
        guard video.id != self.video?.id || error != nil else { return }
        cancelTasks()
        self.video = video
        info = nil
        error = nil
        state = PlaybackState()
        isStarting = true

        tasks = [
            Task {
                do {
                    try await page.play(video.id)
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    self.error = error.localizedDescription
                    page.record(.error, detail: "Playback: \(error.localizedDescription)")
                }
                isStarting = false
            },
            Task {
                do {
                    let info = try await page.watchInfo(video.id)
                    if !Task.isCancelled { self.info = info }
                } catch {
                    if !Task.isCancelled {
                        page.record(.error, detail: "Details: \(error.localizedDescription)")
                    }
                }
            },
        ]
    }

    func close() {
        clear()
        page.stop()
    }

    private func clear() {
        cancelTasks()
        video = nil
        info = nil
        error = nil
        isStarting = false
        isExpanded = false
    }

    func togglePlay() {
        page.control(state.isPaused ? "play" : "pause")
        state.isPaused.toggle() // Feels instant; the page confirms shortly after.
    }

    func seek(to time: Double) {
        let target = max(0, min(time, state.duration))
        state.time = target
        page.control("seek", target)
    }

    func setRate(_ rate: Double) {
        state.rate = rate
        page.control("rate", rate)
    }

    private func cancelTasks() {
        tasks.forEach { $0.cancel() }
        tasks = []
    }
}
