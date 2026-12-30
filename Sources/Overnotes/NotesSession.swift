import AppKit
import Carbon.HIToolbox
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
    private var formatter: MarkdownFormatter?
    /// Whether the formatter may still press the wrong keys, after a change of layout.
    private var needsShortcuts = false
    private let toolbar: SelectionToolbarController
    private let navigator: NoteNavigator
    private var activations: [NotificationCenter.ObservationToken] = []
    private var following: ObservationTracking.Token?
    private var retry: Task<Void, Never>?

    init(process: NSRunningApplication, preferences: Preferences) {
        self.process = process
        self.preferences = preferences
        application = AXUIElementCreateApplication(process.processIdentifier)
        AXUIElement.limitWaiting(to: 1)
        menu = NotesMenu(application: application)
        toolbar = SelectionToolbarController(application: application, menu: menu, preferences: preferences)
        navigator = NoteNavigator(application: application, menu: menu)

        let workspace = NSWorkspace.shared, center = workspace.notificationCenter
        activations = [
            center.addObserver(of: workspace, for: .didActivateApplication) { [weak self] _ in self?.update() },
            center.addObserver(of: workspace, for: .didDeactivateApplication) { [weak self] _ in self?.update() },
        ]
        following = withContinuousObservation(options: .didSet) { [weak self] _ in self?.update() }
        // Overnotes is not the active app, so these would wait until it is.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(followKeyboardLayout),
            name: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil,
            suspensionBehavior: .deliverImmediately)
        update()
    }

    isolated deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        retry?.cancel()
        formatter?.stop()
        toolbar.stop()
        navigator.stop()
    }

    /// Switches the features on or off.
    private func update() {
        retry?.cancel()
        let isActive = NSWorkspace.shared.frontmostApplication == process
        // In another language no command is found, however long this waits.
        let isUsable = isActive && menu.isInEnglish != false
        var isStarted = true
        // Asks for the preference first: only one that is read here is followed.
        if preferences.formatsMarkdown, isUsable {
            isStarted = startFormatter()
        } else {
            formatter?.stop()
            formatter = nil
        }
        if preferences.showsSelectionToolbar, isUsable {
            isStarted = toolbar.start() && isStarted
        } else {
            toolbar.stop()
        }
        if !isActive { navigator.stop() }
        if isStarted { return }
        // Notes is still busy launching, or may not be controlled yet.
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.update() }
        }
    }

    /// The formatter presses keys, and the same command can be on another one now.
    @objc private func followKeyboardLayout() {
        needsShortcuts = true
        update()
    }

    /// Returns whether Notes answered.
    private func startFormatter() -> Bool {
        if formatter != nil, !needsShortcuts { return true }
        // Read each time, which takes a few milliseconds, as they can be changed at any time.
        let shortcuts = menu.shortcuts()
        guard !shortcuts.isEmpty else { return false }
        needsShortcuts = false
        if let formatter {
            formatter.shortcuts = shortcuts
            return true
        }
        guard let formatMenu = menu.formatMenu, let strikethrough = menu.item(for: .strikethrough) else { return false }
        formatter = MarkdownFormatter(
            pid: process.processIdentifier, formatMenu: formatMenu, strikethrough: strikethrough, shortcuts: shortcuts)
        return formatter != nil
    }

    // MARK: For shortcuts and Settings

    func dismissToolbar() { toolbar.dismiss() }

    func goToNote(_ step: ListStep) { navigator.go(step) }

    /// The note in the front window.
    var shownNote: NoteEditor? { NoteEditor(shownIn: application) }

    /// The screen that Notes' front window is on.
    var screen: NSScreen? {
        application.focusedWindow?.frame.flatMap(NSScreen.showing)
    }

    /// - Parameters:
    ///   - previous: The note that Notes showed before.
    ///   - asksForPassword: Runs once Notes may ask for the password of a locked note.
    func focusEditor(
        of note: NoteSummary, after previous: String?, asksForPassword: @escaping @MainActor () -> Void
    ) async {
        await NoteEditor.focus(
            note.identifier, after: previous, in: application, asksForPassword: note.isLocked ? asksForPassword : nil)
    }

    /// Nil when Notes does not answer.
    var isInEnglish: Bool? { menu.isInEnglish }

    func titles(ofCommandsWith shortcuts: Set<Shortcut>) -> [Shortcut: String] {
        menu.titles(ofCommandsWith: shortcuts)
    }
}
