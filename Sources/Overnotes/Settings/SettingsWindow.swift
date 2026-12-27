import AppKit
import OvernotesCore
import SwiftUI

/// The Settings window. It takes up memory only while it is open.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let makeView: () -> SettingsView
    private var window: NSWindow?

    /// - Parameter notesCommand: The title of the Notes command with this shortcut,
    ///   if there is one.
    init(
        preferences: Preferences, hotKey: ScopedHotKey, access: NotesAccess,
        notesCommand: @escaping (Shortcut) -> String?
    ) {
        makeView = {
            SettingsView(preferences: preferences, hotKey: hotKey, access: access, notesCommand: notesCommand)
        }
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        // Plain `activate()` is only a request, and macOS turns it down while another
        // app is active.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        // Gives the focus back to the app that had it. Otherwise Overnotes would stay
        // active without a window. A panel that opens later unhides the app.
        if NSApp.isActive { NSApp.hide(nil) }
    }

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: makeView())
        content.sizingOptions = .preferredContentSize
        let window = MenulessWindow(contentViewController: content)
        window.title = "Overnotes Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Until its first layout the window is one point wide, which `center` would go by.
        window.setContentSize(content.sizeThatFits(in: .zero))
        window.center()
        return window
    }
}

/// Overnotes has no menu bar, so the window has to answer Command-W itself.
private final class MenulessWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              event.charactersIgnoringModifiers == "w"
        else { return false }
        performClose(nil)
        return true
    }
}
