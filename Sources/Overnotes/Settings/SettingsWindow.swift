import AppKit
import OvernotesCore
import SwiftUI

/// The Settings window. It takes up memory only while it is open, and Overnotes has a
/// Dock icon and a menu bar of its own just as long.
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
        NSApp.mainMenu = Self.menu
        NSApp.setActivationPolicy(.regular)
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
        NSApp.setActivationPolicy(.accessory)
    }

    private static let menu: NSMenu = {
        let commands = NSMenu()
        commands.addItem(withTitle: "Close Settings", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let menu = NSMenu()
        menu.addItem(withTitle: "Overnotes", action: nil, keyEquivalent: "").submenu = commands
        return menu
    }()

    private func makeWindow() -> NSWindow {
        let content = NSHostingController(rootView: makeView())
        content.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: content)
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
