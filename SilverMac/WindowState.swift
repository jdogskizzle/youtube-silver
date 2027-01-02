import AppKit
import Combine

/// Tracks full screen, and handles the single-key shortcuts of YouTube's site.
@MainActor
final class WindowState: ObservableObject {
    @Published private(set) var isFullScreen = false
    /// Whether the window covers the screen without a space of its own.
    @Published private(set) var isCovering = false
    var fillsScreen: Bool { isFullScreen || isCovering }
    /// Changes to ask the search field for the keyboard.
    @Published private(set) var searchRequests = 0
    /// Changes when a shortcut is used, so that the controls show its effect.
    @Published private(set) var keyPresses = 0

    private let stores: Stores
    private var player: Player { stores.player }
    /// How the window was before it covered the screen.
    private var before: Look?
    private struct Look {
        weak var window: NSWindow?
        let frame: NSRect
        let style: NSWindow.StyleMask
        let behavior: NSWindow.CollectionBehavior
        /// Goes away with the title bar, and does not return by itself.
        let toolbar: NSToolbar?
        let toolbarStyle: NSWindow.ToolbarStyle
        let titleVisibility: NSWindow.TitleVisibility
    }

    private var watches: [AnyCancellable] = []
    private var monitor: Any?
    private var frame: NSRect?

    init(stores: Stores) {
        self.stores = stores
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
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                guard let window = self?.before?.window, let screen = window.screen else { return }
                window.setFrame(screen.frame, display: true)
            }
            .store(in: &watches)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, self.handle(event) else { return event }
            return nil
        }
    }

    private static func fit(_ window: NSWindow) {
        guard let screen = window.screen?.visibleFrame, window.styleMask.contains(.titled), !window.styleMask.contains(.fullScreen),
              window.frame.width > screen.width || window.frame.height > screen.height else { return }
        let width = min(window.frame.width, screen.width), height = min(window.frame.height, screen.height)
        window.setFrame(NSRect(
            x: min(max(window.frame.minX, screen.minX), screen.maxX - width),
            y: min(max(window.frame.minY, screen.minY), screen.maxY - height),
            width: width, height: height), display: true)
    }

    func focusSearch() {
        uncover()
        searchRequests += 1
    }

    func toggleFullScreen() {
        if isCovering { return uncover() }
        guard let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        if !isFullScreen, stores.settings.values.playback.fillsScreenInPlace, player.isExpanded, player.video != nil {
            cover(with: window)
        } else {
            window.toggleFullScreen(nil)
        }
    }

    /// Lets the window itself grow over the screen. Moving the video to another
    /// window instead often leaves it black.
    private func cover(with window: NSWindow) {
        guard let screen = window.screen ?? .main else { return }
        before = Look(
            window: window, frame: window.frame, style: window.styleMask, behavior: window.collectionBehavior,
            toolbar: window.toolbar, toolbarStyle: window.toolbarStyle, titleVisibility: window.titleVisibility)
        isCovering = true
        NSApp.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        window.collectionBehavior = [.fullScreenNone]
        // Still resizable, as it would refuse the keyboard otherwise.
        window.styleMask.subtract([.titled, .closable, .miniaturizable])
        // Without a title bar, VoiceOver would not take it for a window.
        window.setAccessibilityRole(.window)
        window.setAccessibilitySubrole(.standardWindow)
        window.hasShadow = false
        window.setFrame(screen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
    }

    func uncover() {
        guard let look = before else { return }
        before = nil
        isCovering = false
        NSApp.presentationOptions = []
        guard let window = look.window else { return }
        window.styleMask = look.style
        window.toolbar = look.toolbar
        window.toolbarStyle = look.toolbarStyle
        window.titleVisibility = look.titleVisibility
        window.collectionBehavior = look.behavior
        window.hasShadow = true
        window.setFrame(look.frame, display: true)
        window.makeKeyAndOrderFront(nil)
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
            if fillsScreen { toggleFullScreen() } else if player.isExpanded { player.isExpanded = false } else { return false }
        case 123: player.seek(to: time - 5)
        case 124: player.seek(to: time + 5)
        case 125 where player.isExpanded: player.volume = max(0, player.volume - 0.05)
        case 126 where player.isExpanded: player.volume = min(1, player.volume + 0.05)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "k": player.togglePlay()
            case "j": player.skip(-1)
            case "l": player.skip(1)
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
