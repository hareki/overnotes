import AppKit
import Carbon.HIToolbox
import Observation
import OvernotesCore

/// The hot key for Quick Open. It exists only while Notes is frontmost, so the same
/// keys stay free in every other app.
@MainActor @Observable
final class ScopedHotKey {
    /// Another app holds the shortcut, so pressing it does nothing here.
    private(set) var isTaken = false

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let action: () -> Void
    @ObservationIgnored private var hotKey: EventHotKeyRef?
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var activation: NotificationCenter.ObservationToken?
    @ObservationIgnored private var following: ObservationTracking.Token?

    init(preferences: Preferences, action: @escaping () -> Void) {
        self.preferences = preferences
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, _, context in
                let hotKey = Unmanaged<ScopedHotKey>.fromOpaque(context!).takeUnretainedValue()
                MainActor.assumeIsolated { hotKey.action() }
                return noErr
            },
            1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let workspace = NSWorkspace.shared
        activation = workspace.notificationCenter.addObserver(of: workspace, for: .didActivateApplication) {
            [weak self] _ in self?.followFrontmostApp()
        }
        following = withContinuousObservation(options: .didSet) { [weak self] _ in self?.register() }
        register()
    }

    isolated deinit {
        unregister()
        RemoveEventHandler(handler)
    }

    private var isNotesFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == NotesApp.bundleIdentifier
    }

    private func followFrontmostApp() {
        if isNotesFrontmost { register() } else { unregister() }
    }

    /// Tries the shortcut even while another app is frontmost, to learn whether it
    /// is taken. Only an exclusive hot key reports that, and only against another
    /// exclusive one: over any other kind it wins.
    private func register() {
        unregister()
        let shortcut = preferences.quickOpenShortcut
        let id = EventHotKeyID(signature: 0x4F56_4E54, id: 1)
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers, id, GetEventDispatcherTarget(),
            OptionBits(kEventHotKeyExclusive), &hotKey)
        isTaken = status != noErr
        if !isNotesFrontmost { unregister() }
    }

    private func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}
