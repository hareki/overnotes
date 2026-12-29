import AppKit
import Observation
import OvernotesAccessibility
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
    private let toolbar: SelectionToolbarController
    private let navigator: NoteNavigator
    private var activations: [NotificationCenter.ObservationToken] = []
    private var following: ObservationTracking.Token?
    private var retry: Task<Void, Never>?

    init(process: NSRunningApplication, preferences: Preferences) {
        self.process = process
        self.preferences = preferences
        application = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 1)
        menu = NotesMenu(application: application)
        toolbar = SelectionToolbarController(application: application, menu: menu, preferences: preferences)
        navigator = NoteNavigator(application: application, menu: menu)

        let workspace = NSWorkspace.shared, center = workspace.notificationCenter
        activations = [
            center.addObserver(of: workspace, for: .didActivateApplication) { [weak self] _ in self?.update() },
            center.addObserver(of: workspace, for: .didDeactivateApplication) { [weak self] _ in self?.update() },
        ]
        following = withContinuousObservation(options: .didSet) { [weak self] _ in self?.update() }
        update()
    }

    isolated deinit {
        retry?.cancel()
        formatter?.stop()
        toolbar.stop()
        navigator.stop()
    }

    /// Switches the features on or off.
    private func update() {
        let isActive = NSWorkspace.shared.frontmostApplication == process
        // Asks for the preference first: only one that is read here is followed.
        if preferences.formatsMarkdown, isActive {
            startFormatter()
        } else {
            formatter?.stop()
            formatter = nil
        }
        if preferences.showsSelectionToolbar, isActive {
            toolbar.start()
        } else {
            toolbar.stop()
        }
        if !isActive { navigator.stop() }
    }

    private func startFormatter() {
        guard formatter == nil else { return }
        if shortcuts.isEmpty { shortcuts = menu.shortcuts() }
        guard !shortcuts.isEmpty, let formatMenu = menu.formatMenu,
              let strikethrough = menu.item(for: .strikethrough)
        else {
            // Notes is still busy launching, or may not be controlled yet.
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.update() }
            }
            return
        }
        formatter = MarkdownFormatter(
            pid: process.processIdentifier, formatMenu: formatMenu, strikethrough: strikethrough, shortcuts: shortcuts)
    }

    // MARK: For shortcuts and Settings

    func dismissToolbar() { toolbar.dismiss() }

    func goToNote(_ step: ListStep) { navigator.go(step) }

    /// The note in the front window. Most of the time it has the focus, which saves a
    /// search through the window.
    var shownNote: String? {
        (NoteEditor(focusedIn: application) ?? NoteEditor(shownIn: application))?.noteIdentifier
    }

    /// The screen that Notes' front window is on.
    var screen: NSScreen? {
        application.focusedWindow?.frame.flatMap(NSScreen.showing)
    }

    func focusEditor(of note: String) async {
        await NoteEditor.focus(note, in: application)
    }

    func titles(ofCommandsWith shortcuts: Set<Shortcut>) -> [Shortcut: String] {
        menu.titles(ofCommandsWith: shortcuts)
    }
}
