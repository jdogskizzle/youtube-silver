import SwiftUI
import WebKit

// What the iPhone and Mac do differently, so that shared screens need not ask.

#if os(macOS)
import AppKit

enum Platform {
    static let deviceName = "Mac"
    static let isPad = false

    /// Held while clicking to open something in the background, as in browsers.
    static var wantsBackground: Bool { NSEvent.modifierFlags.contains(.command) }

    static func open(_ url: URL) { NSWorkspace.shared.open(url) }
    static func playSkipSound() { NSSound(named: "Tink")?.play() }
}

extension NSColor {
    static let systemBackground = NSColor.textBackgroundColor
    static let secondarySystemBackground = tint(0.06)
    static let secondarySystemFill = tint(0.13)

    private static func tint(_ opacity: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return (isDark ? NSColor.white : .black).withAlphaComponent(isDark ? opacity * 1.5 : opacity)
        }
    }
}

extension ToolbarItemPlacement {
    static let done = ToolbarItemPlacement.confirmationAction
}

/// A sheet with its own title, buttons and pages.
struct SheetStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack { content() }
            .frame(width: 520, height: 600)
            .buttonStyle(.automatic)
    }
}

extension View {
    /// The window's title already says which page is open.
    func pageTitle(_ title: String) -> some View { self }
    func inlineTitle() -> some View { self }
    func webAddressField() -> some View { disableAutocorrection(true) }

    func filterField(_ text: Binding<String>, prompt: String) -> some View {
        safeAreaInset(edge: .top) {
            TextField(prompt, text: text).textFieldStyle(.roundedBorder)
                .padding(12).background(.bar)
        }
    }
}

struct WebViewHost: NSViewRepresentable {
    let make: () -> WKWebView

    func makeNSView(context: Context) -> WKWebView { make() }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
#else
import AudioToolbox
import UIKit

enum Platform {
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    static let deviceName = isPad ? "iPad" : "iPhone"
    static let wantsBackground = false

    static func open(_ url: URL) { UIApplication.shared.open(url) }
    static func playSkipSound() { AudioServicesPlaySystemSound(1057) }

    /// The video fills the screen whenever the phone's display is sideways. The
    /// iPad does not use this, as it is often sideways.
    @MainActor
    static func setFullScreen(_ isFullScreen: Bool) {
        if #available(iOS 16, *) {
            let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
            scene?.requestGeometryUpdate(
                .iOS(interfaceOrientations: isFullScreen ? .landscapeRight : .portrait))
        } else {
            let orientation: UIInterfaceOrientation = isFullScreen ? .landscapeRight : .portrait
            UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
        }
    }
}

extension ToolbarItemPlacement {
    static let done = ToolbarItemPlacement.automatic
}

/// A sheet with its own title, buttons and pages.
struct SheetStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationView { content() }.navigationViewStyle(.stack)
    }
}

extension View {
    func pageTitle(_ title: String) -> some View { navigationTitle(title) }
    func inlineTitle() -> some View { navigationBarTitleDisplayMode(.inline) }
    func webAddressField() -> some View {
        keyboardType(.URL).textInputAutocapitalization(.never).disableAutocorrection(true)
    }

    func filterField(_ text: Binding<String>, prompt: String) -> some View {
        searchable(text: text, prompt: prompt)
    }
}

struct WebViewHost: UIViewRepresentable {
    let make: () -> WKWebView

    func makeUIView(context: Context) -> WKWebView { make() }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
#endif
