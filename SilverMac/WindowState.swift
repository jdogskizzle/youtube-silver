import AppKit
import Combine

/// Tracks full screen, and handles the single-key shortcuts of YouTube's site.
@MainActor
final class WindowState: ObservableObject {
    @Published private(set) var isFullScreen = false
    /// Changes to ask the search field for the keyboard.
    @Published private(set) var searchRequests = 0
    /// Changes when a shortcut is used, so that the controls show its effect.
    @Published private(set) var keyPresses = 0

    private let player: Player
    private let router: Router
    private var watches: [AnyCancellable] = []
    private var monitor: Any?
    private var frame: NSRect?

    init(player: Player, router: Router) {
        self.player = player
        self.router = router
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.willEnterFullScreenNotification)
            .sink { [weak self] note in
                self?.isFullScreen = true
                self?.frame = (note.object as? NSWindow)?.frame
            }
            .store(in: &watches)
        center.publisher(for: NSWindow.willExitFullScreenNotification)
            .sink { [weak self] _ in self?.isFullScreen = false }.store(in: &watches)
        // SwiftUI may return to the size it wanted at first, which can be larger than the screen.
        center.publisher(for: NSWindow.didExitFullScreenNotification)
            .sink { [weak self] note in
                guard let window = note.object as? NSWindow, let frame = self?.frame else { return }
                window.setFrame(frame, display: true)
            }
            .store(in: &watches)
        // The remembered or default size can also be from a larger screen.
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didChangeScreenNotification] {
            center.publisher(for: name).sink { note in (note.object as? NSWindow).map(Self.fit) }.store(in: &watches)
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.handle(event) else { return event }
            return nil
        }
    }

    private static func fit(_ window: NSWindow) {
        guard let screen = window.screen?.visibleFrame, !window.styleMask.contains(.fullScreen),
              window.frame.width > screen.width || window.frame.height > screen.height else { return }
        let width = min(window.frame.width, screen.width), height = min(window.frame.height, screen.height)
        window.setFrame(NSRect(
            x: min(max(window.frame.minX, screen.minX), screen.maxX - width),
            y: min(max(window.frame.minY, screen.minY), screen.maxY - height),
            width: width, height: height), display: true)
    }

    func focusSearch() { searchRequests += 1 }

    func toggleFullScreen() {
        (NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible })?.toggleFullScreen(nil)
    }

    /// Returns whether the key was used here.
    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        guard modifiers.isEmpty, let window = event.window, window == NSApp.mainWindow,
              window.attachedSheet == nil, !(window.firstResponder is NSText),
              player.video != nil else { return false }
        let time = player.playback.state.time, duration = player.playback.state.duration
        switch event.keyCode {
        case 49: player.togglePlay()
        case 53:
            if isFullScreen { toggleFullScreen() } else if player.isExpanded { player.isExpanded = false } else { return false }
        case 123: player.seek(to: time - 5)
        case 124: player.seek(to: time + 5)
        case 125 where player.isExpanded: player.volume = max(0, player.volume - 0.05)
        case 126 where player.isExpanded: player.volume = min(1, player.volume + 0.05)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "k": player.togglePlay()
            case "j": player.seek(to: time - 10)
            case "l": player.seek(to: time + 10)
            case "m": player.toggleMute()
            case "c": player.toggleCaptions()
            case "f":
                player.isExpanded = true
                toggleFullScreen()
            case "<": player.setRate(max(0.25, player.playback.state.rate - 0.25))
            case ">": player.setRate(min(2, player.playback.state.rate + 0.25))
            case let key? where duration > 0 && key.count == 1 && Int(key) != nil:
                player.seek(to: duration * Double(Int(key)!) / 10)
            default: return false
            }
        }
        keyPresses += 1
        return true
    }
}
