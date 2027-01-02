import SwiftUI

@main
struct SilverMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var stores: Stores
    @StateObject private var window: WindowState
    @StateObject private var updater = Updater()

    init() {
        let stores = Stores()
        _stores = StateObject(wrappedValue: stores)
        let window = WindowState(player: stores.player, router: stores.router)
        _window = StateObject(wrappedValue: window)
        AppDelegate.stores = stores
    }

    var body: some Scene {
        Window("Silver", id: "main") {
            MacRootView()
                .stores(stores)
                .environmentObject(window)
                .frame(minWidth: 800, minHeight: 520)
                .onOpenURL { url in
                    // Such as silver://open?url=https://youtu.be/…
                    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                    if let link = items?.first(where: { $0.name == "url" })?.value { stores.router.openLink(link) }
                }
        }
        .defaultSize(width: 1280, height: 820)
        .commands { MacCommands(stores: stores, player: stores.player, window: window, updater: updater) }

        Settings {
            TabView {
                PlaybackSettingsView().tabItem { Label("Playback", systemImage: "play.rectangle") }
                SponsorBlockSettingsView().tabItem { Label("SponsorBlock", systemImage: "forward.end") }
                DeArrowSettingsView().tabItem { Label("DeArrow", systemImage: "textformat") }
                SyncSettingsView().tabItem { Label("Tabs", systemImage: "icloud") }
                UpdateSettingsView(updater: updater).tabItem { Label("Updates", systemImage: "arrow.down.circle") }
            }
            .formStyle(.grouped)
            .frame(width: 560, height: 560)
            .stores(stores)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var stores: Stores?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let stores = Self.stores else { return .terminateNow }
        stores.player.stopForGood()
        guard stores.cloud.needsToFinish else { return .terminateNow }
        Task {
            await stores.cloud.finish()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
