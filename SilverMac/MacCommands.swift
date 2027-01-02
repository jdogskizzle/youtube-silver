import SwiftUI

struct MacCommands: Commands {
    let stores: Stores
    @ObservedObject var player: Player
    let window: WindowState
    @ObservedObject var updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.check() }.disabled(!updater.canCheck)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Search") { window.focusSearch() }.keyboardShortcut("t")
            Button("Open Link from Clipboard") {
                let text = NSPasteboard.general.string(forType: .string) ?? ""
                if !stores.router.openLink(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    stores.page.show("The clipboard has no YouTube link")
                }
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
            Button("Reopen Closed Video") { player.reopenClosed() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(player.recentlyClosed.isEmpty)
        }
        CommandGroup(replacing: .saveItem) {
            Button(player.list.current == nil ? "Close Window" : "Close Video") {
                let isSettings = NSApp.keyWindow?.identifier?.rawValue.contains("Settings") ?? false
                if !isSettings, let id = player.list.currentID { player.close(id) } else { NSApp.keyWindow?.performClose(nil) }
            }
            .keyboardShortcut("w")
        }
        CommandGroup(after: .textEditing) {
            Button("Find") { window.focusSearch() }.keyboardShortcut("f")
        }
        CommandGroup(before: .toolbar) {
            Button("Reload") { stores.router.reload() }.keyboardShortcut("r")
            Divider()
        }
        CommandMenu("Playback") {
            Group {
                Button("Play or Pause") { player.togglePlay() }
                Button("Captions") { player.toggleCaptions() }
                Button("Mute") { player.toggleMute() }
                Button("Picture in Picture") { player.toggleFloating() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
            }
            .disabled(player.video == nil)
        }
        CommandMenu("Videos") {
            Button("Next Video") { player.selectTab(offset: 1) }.keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Video") { player.selectTab(offset: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Menu("Recently Closed") {
                ForEach(player.recentlyClosed.prefix(15)) { tab in
                    Button(tab.video.title) { player.reopenClosed(tab.id) }
                }
            }
            .disabled(player.recentlyClosed.isEmpty)
            Divider()
            ForEach(Array(player.list.tabs.prefix(9).enumerated()), id: \.element.id) { index, tab in
                Button(tab.video.title) { player.select(tab.id) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
    }
}
