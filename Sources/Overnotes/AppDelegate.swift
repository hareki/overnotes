import AppKit
import OvernotesCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences()
    private var session: NotesSession?
    private var quickOpen: QuickOpenController?
    private var hotKeys: ScopedHotKeys?
    private var settings: SettingsWindow?
    private var menuBarItem: MenuBarItem?
    private var lifetime: NotesLifetime?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await start() }
    }

    /// Opening Overnotes again, or clicking its Dock icon, leads to Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        settings?.show()
        return false
    }

    private func start() async {
        // First, so that the other copy lets go of the shortcuts and the key tap.
        let hadSettingsOpen = await OtherCopies.quit()

        let hotKeys = ScopedHotKeys(preferences: preferences) { [weak self] in self?.perform($0) }
        let settings = SettingsWindow { [weak self, preferences] in
            SettingsView(
                preferences: preferences, hotKeys: hotKeys, access: NotesAccess(),
                isNotesInEnglish: { self?.session?.isInEnglish },
                notesCommands: { self?.session?.titles(ofCommandsWith: $0) ?? [:] })
        }
        let quickOpen = QuickOpenController(
            preferences: preferences,
            didOpen: { [weak self] in await self?.follow($0, after: $1, asksForPassword: $2) },
            openSettings: settings.show)
        self.quickOpen = quickOpen
        self.hotKeys = hotKeys
        self.settings = settings
        menuBarItem = MenuBarItem(openSettings: settings.show)
        lifetime = NotesLifetime(
            onAttach: { [weak self, preferences] in
                self?.session = NotesSession(process: $0, preferences: preferences)
            },
            onDetach: { [weak self] in
                self?.session = nil
                quickOpen.close()
            })

        if hadSettingsOpen || !LaunchAgent.startedThisProcess { settings.show() }
        // Last: it may start a newer copy, which takes over the window only once it is open.
        try? LaunchAgent.repair()
    }

    private func perform(_ action: ShortcutAction) {
        session?.dismissToolbar()
        switch action {
        case .quickOpen:
            quickOpen?.toggle(over: session?.screen, openNote: session?.shownNote)
        case .previousNote, .nextNote:
            quickOpen?.close()
            session?.goToNote(action == .nextNote ? .next : .previous)
        }
    }

    private func follow(
        _ destination: NoteDestination, after previousNote: String?, asksForPassword: @escaping @MainActor () -> Void
    ) async {
        guard case .note(let note) = destination else { return }
        await session?.focusEditor(of: note, after: previousNote, asksForPassword: asksForPassword)
    }
}
