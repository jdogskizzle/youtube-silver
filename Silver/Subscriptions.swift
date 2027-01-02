import Combine
import Foundation

/// Which channels the account follows. YouTube's pages do not reliably say so,
/// which is why the account's own list has a say too.
@MainActor
final class Subscriptions: ObservableObject {
    private let page: YouTubePage
    /// Nil until loaded.
    @Published private var known: Set<String>?
    /// What was changed here, which the list may not show yet.
    @Published private var changes: [String: Bool] = [:]
    private var loadedAt: Date?
    private var loading: Task<Void, Never>?
    private var watch: AnyCancellable?

    init(page: YouTubePage) {
        self.page = page
        watch = page.$session.dropFirst().sink { [weak self] _ in self?.reset() }
    }

    private func reset() {
        loading?.cancel()
        (known, changes, loadedAt, loading) = (nil, [:], nil, nil)
    }

    /// Nil while it is not known yet.
    /// - Parameter said: what the channel's or video's page said.
    func state(of channel: Channel, said: Bool?) -> Bool? {
        guard page.isSignedIn else { return false }
        if let change = changes[channel.id] { return change }
        if said == true || known?.contains(channel.id) == true { return true }
        return known == nil ? nil : false
    }

    /// Loads the list unless it is recent.
    func load() async {
        guard page.isSignedIn else { return }
        if let date = loadedAt, Date().timeIntervalSince(date) < 600 { return }
        if loading == nil {
            loading = Task {
                do {
                    let list = try await page.subscribedChannels()
                    guard !Task.isCancelled else { return }
                    known = Set(list.map(\.id))
                    loadedAt = Date()
                } catch {
                    guard !Task.isCancelled else { return }
                    page.record(.error, detail: "Subscriptions: \(error.localizedDescription)")
                    known = known ?? []
                }
                loading = nil
            }
        }
        await loading?.value
    }

    /// Shows the change at once and takes it back if YouTube refuses it.
    func set(_ subscribed: Bool, _ channel: Channel) {
        let old = changes[channel.id], session = page.session
        changes[channel.id] = subscribed
        Task {
            do { try await page.setSubscribed(subscribed, to: channel.id) } catch {
                guard page.session == session else { return }
                changes[channel.id] = old
                page.show("Not saved. \(error.localizedDescription)")
            }
        }
    }
}
