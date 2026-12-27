import AppKit
import Observation
import OvernotesCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var session: NotesSession?
    private var quickOpen: QuickOpenController?
    private var hotKey: ScopedHotKey?
    private var settings: SettingsWindow?
    private var menuBarItem: MenuBarItem?
    private var lifetime: NotesLifetime?
    private var following: ObservationTracking.Token?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await start() }
    }

    /// Opening Overnotes again, or clicking its Dock icon, leads to Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings?.show()
        return false
    }

    private func start() async {
        // First, so that the other copy lets go of the shortcut and the key tap.
        let hadSettingsOpen = await OtherCopies.quit()

        let quickOpen = QuickOpenController(
            preferences: preferences,
            didOpen: { [weak self] in await self?.follow($0) },
            openSettings: { [weak self] in self?.settings?.show() })
        let hotKey = ScopedHotKey(preferences.quickOpenShortcut) { [weak self] in
            self?.session?.dismissToolbar()
            quickOpen.toggle(over: self?.session?.screen, openNote: self?.session?.shownNote)
        }
        let settings = SettingsWindow(
            preferences: preferences, hotKey: hotKey, access: NotesAccess(),
            notesCommand: { [weak self] in self?.session?.title(ofCommandWith: $0) })
        let lifetime = NotesLifetime(
            onAttach: { [weak self, preferences] in
                self?.session = NotesSession(process: $0, preferences: preferences)
            },
            onDetach: { [weak self] in
                self?.session = nil
                quickOpen.close()
            })
        self.quickOpen = quickOpen
        self.hotKey = hotKey
        self.settings = settings
        menuBarItem = MenuBarItem(openSettings: settings.show)
        self.lifetime = lifetime

        following = withContinuousObservation(options: .didSet) { [weak self, preferences] _ in
            hotKey.shortcut = preferences.quickOpenShortcut
            _ = (preferences.formatsMarkdown, preferences.showsSelectionToolbar)
            self?.session?.update()
        }
        lifetime.start()
        if hadSettingsOpen || !LaunchAgent.startedThisProcess { settings.show() }
        // Last: it may start a newer copy, which takes over the window only once it is open.
        try? LaunchAgent.repair()
    }

    private func follow(_ destination: NoteDestination) async {
        guard case .note(let note) = destination else { return }
        await session?.focusEditor(of: note.identifier)
    }
}
