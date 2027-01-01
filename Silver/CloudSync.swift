import CloudKit
import Combine
import Foundation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Keeps the player's tabs the same on all of the person's devices. It asks
/// iCloud for news every few seconds while the app is in use, which arrives
/// sooner and more dependably than waiting to be notified.
@MainActor
final class CloudSync: ObservableObject {
    enum Status: Equatable {
        case off, unavailable, noAccount, connecting, upToDate
        case failed(String)
    }

    @Published private(set) var status = Status.off
    /// What another device is playing, to continue here.
    @Published private(set) var elsewhere: SyncedTab?
    @Published var isOn = UserDefaults.standard.object(forKey: onKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isOn, forKey: Self.onKey)
            if isOn != oldValue { restart() }
        }
    }

    private static let onKey = "syncsTabs"
    private let player: Player
    private let store: TabStore?
    private var loop: Task<Void, Never>?
    private var round: Task<TimeInterval, Never>?
    private var sleep: Task<Void, Never>?
    private var isKicked = false
    private var failures = 0
    private var dismissed: Date?
    private var watches: [AnyCancellable] = []

    init(player: Player) {
        self.player = player
        store = Self.makeStore()
        player.onTabsSaved = { [weak self] in self?.tabsSaved() }
        let center = NotificationCenter.default
        #if os(iOS)
        let active = UIApplication.didBecomeActiveNotification
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.finishInBackground() }.store(in: &watches)
        #else
        let active = NSApplication.didBecomeActiveNotification
        #endif
        center.publisher(for: active).sink { [weak self] _ in self?.kick(force: true) }.store(in: &watches)
        center.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.store?.reset()
                self?.kick(force: true)
            }
            .store(in: &watches)
        restart()
    }

    private static func makeStore() -> TabStore? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-syncFolder"), index + 1 < arguments.count {
            return FolderStore(arguments[index + 1])
        }
        #endif
        return CloudStore()
    }

    // MARK: Continuing here

    func continueHere() {
        guard let tab = elsewhere else { return }
        elsewhere = nil
        player.play(tab.video, in: tab.playlist)
    }

    func dismissElsewhere() {
        dismissed = elsewhere?.watch.session
        elsewhere = nil
    }

    private func updateElsewhere() {
        var tab = isOn && store != nil ? player.sync.playingElsewhere(at: Date()) : nil
        if tab?.watch.session == dismissed { tab = nil }
        if tab?.id != elsewhere?.id || tab?.watch.session != elsewhere?.watch.session { elsewhere = tab }
    }

    // MARK: Exchanging

    private func restart() {
        loop?.cancel()
        sleep?.cancel()
        guard store != nil else { return status = .unavailable }
        updateElsewhere()
        guard isOn else { return status = .off }
        store?.reset()
        status = .connecting
        failures = 0
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = await self?.exchange(), !Task.isCancelled else { return }
                await self?.rest(wait)
            }
        }
    }

    private func rest(_ seconds: TimeInterval) async {
        if isKicked { return isKicked = false }
        let task = Task { _ = try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
        sleep = task
        await task.value
        isKicked = false
    }

    private func kick(force: Bool = false) {
        // After a failure, wait as long as iCloud asked to.
        guard force || failures == 0 else { return }
        isKicked = true
        sleep?.cancel()
    }

    private func tabsSaved() {
        updateElsewhere()
        if isOn, !player.sync.pending.isEmpty { kick() }
    }

    /// Stores every change made so far and collects the others'. Returns how
    /// long to wait before the next time.
    @discardableResult
    private func exchange() async -> TimeInterval {
        if let running = round { _ = await running.value }
        let task = Task { await exchangeNow() }
        round = task
        let wait = await task.value
        if round == task { round = nil }
        return wait
    }

    private func exchangeNow() async -> TimeInterval {
        guard isOn, let store = store else { return 60 }
        do {
            let news = try await store.fetch()
            player.receive(news)
            var old = news.isComplete ? player.clearOldTabs() : []
            for _ in 0..<5 where !(player.sync.pending.isEmpty && old.isEmpty) {
                let result = try await store.save(player.sync.pending, deleting: old)
                old = []
                player.stored(result.stored)
                if !result.conflicts.isEmpty { player.receive(TabNews(tabs: result.conflicts)) }
            }
            updateElsewhere()
            failures = 0
            if status != .upToDate { status = .upToDate }
            if player.isPlaying { return 3 }
            // What plays elsewhere may be stopped and continued here any moment.
            return isActive || player.sync.playingElsewhere(at: Date()) != nil ? 5 : 20
        } catch is CloudStore.NoAccount {
            status = .noAccount
            failures += 1
            return 60
        } catch {
            updateElsewhere()
            failures += 1
            status = .failed(error.localizedDescription)
            let asked = (error as? CKError)?.retryAfterSeconds ?? 0
            return max(asked, min(60, pow(2, Double(failures))))
        }
    }

    private var isActive: Bool {
        #if os(iOS)
        return UIApplication.shared.applicationState == .active
        #else
        return NSApplication.shared.isActive
        #endif
    }

    // MARK: Leaving

    #if os(iOS)
    /// The system stops the app moments after it is left.
    private func finishInBackground() {
        guard isOn, store != nil else { return }
        var id = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
        Task {
            await exchange()
            end()
        }
    }
    #else
    /// Whether there is something to wait for before quitting.
    var needsToFinish: Bool { isOn && status == .upToDate && !player.sync.pending.isEmpty }

    /// Stores the last position, giving up after a few seconds.
    func finish() async {
        let work = Task { await exchange() }
        for _ in 0..<30 where !player.sync.pending.isEmpty {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        work.cancel()
    }
    #endif
}
