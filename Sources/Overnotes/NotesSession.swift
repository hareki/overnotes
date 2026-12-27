import AppKit
import OvernotesCore

/// Everything Overnotes does inside Notes, for as long as one run of Notes lasts.
///
/// The key tap and the observers exist only while Notes is the active app.
@MainActor
final class NotesSession {
    private let process: NSRunningApplication
    private let application: AXUIElement
    private let menu: NotesMenu
    private let preferences: Preferences
    private var shortcuts: [NotesCommand: Shortcut] = [:]
    private var formatter: MarkdownFormatter?
    private var toolbar: SelectionToolbarController?
    private var activations: [any NSObjectProtocol] = []
    private var retry: Task<Void, Never>?

    init(process: NSRunningApplication, preferences: Preferences) {
        self.process = process
        self.preferences = preferences
        application = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 1)
        menu = NotesMenu(application: application)

        let center = NSWorkspace.shared.notificationCenter
        activations = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification]
            .map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.update() }
                }
            }
        update()
    }

    isolated deinit {
        activations.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        retry?.cancel()
        formatter?.stop()
        toolbar?.stop()
    }

    /// Switches the features on or off. Call when the preferences change.
    func update() {
        let isActive = NSWorkspace.shared.frontmostApplication == process
        if isActive, preferences.formatsMarkdown {
            startFormatter()
        } else {
            formatter?.stop()
            formatter = nil
        }
        if isActive, preferences.showsSelectionToolbar {
            let toolbar = toolbar ?? SelectionToolbarController(
                application: application, menu: menu, preferences: preferences)
            self.toolbar = toolbar
            toolbar.start(pid: process.processIdentifier)
        } else {
            toolbar?.stop()
        }
    }

    private func startFormatter() {
        guard formatter == nil else { return }
        if shortcuts.isEmpty { shortcuts = menu.shortcuts() }
        guard !shortcuts.isEmpty else {
            // Notes is still busy launching, or may not be controlled yet.
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.update() }
            }
            return
        }
        formatter = MarkdownFormatter(pid: process.processIdentifier, shortcuts: shortcuts)
    }

    // MARK: For Quick Open and Settings

    func dismissToolbar() { toolbar?.dismiss() }

    var shownNote: String? { NoteEditor(shownIn: application)?.noteIdentifier }

    /// The screen that Notes' front window is on.
    var screen: NSScreen? {
        guard let window: AXUIElement = application.value(kAXFocusedWindowAttribute),
              let frame = window.value("AXFrame", as: AXValue.self)?.rect?.flippedForAppKit
        else { return nil }
        return .showing(frame)
    }

    /// Puts the caret in a note that Notes is about to show.
    func focusEditor(of note: String) async {
        for _ in 0..<50 {
            if let editor = NoteEditor(shownIn: application), editor.noteIdentifier == note {
                editor.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func title(ofCommandWith shortcut: Shortcut) -> String? {
        menu.title(ofCommandWith: shortcut)
    }
}
