import AppKit
import Carbon.HIToolbox
import Observation
import OvernotesCore

/// The hot keys of Overnotes. They exist only while Notes is frontmost, so the same
/// keys stay free in every other app.
@MainActor @Observable
final class ScopedHotKeys {
    /// The actions whose shortcut another app holds, so pressing it does nothing here.
    private(set) var taken: Set<ShortcutAction> = []

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let perform: (ShortcutAction) -> Void
    @ObservationIgnored private var hotKeys: [EventHotKeyRef] = []
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var activation: NotificationCenter.ObservationToken?
    @ObservationIgnored private var following: ObservationTracking.Token?

    init(preferences: Preferences, perform: @escaping (ShortcutAction) -> Void) {
        self.preferences = preferences
        self.perform = perform
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context in
                var id = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &id)
                let hotKeys = Unmanaged<ScopedHotKeys>.fromOpaque(context!).takeUnretainedValue()
                let action = ShortcutAction.allCases[Int(id.id)]
                MainActor.assumeIsolated { hotKeys.perform(action) }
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

    /// Tries the shortcuts even while another app is frontmost, to learn whether they
    /// are taken. Only an exclusive hot key reports that, and only against another
    /// exclusive one: over any other kind it wins.
    private func register() {
        unregister()
        var taken: Set<ShortcutAction> = []
        for (index, action) in ShortcutAction.allCases.enumerated() {
            guard let shortcut = preferences.shortcuts[action] else { continue }
            let id = EventHotKeyID(signature: 0x4F56_4E54, id: UInt32(index))
            var hotKey: EventHotKeyRef?
            let status = RegisterEventHotKey(
                shortcut.keyCode, shortcut.modifiers, id, GetEventDispatcherTarget(),
                OptionBits(kEventHotKeyExclusive), &hotKey)
            if status == noErr, let hotKey { hotKeys.append(hotKey) } else { taken.insert(action) }
        }
        self.taken = taken
        if !isNotesFrontmost { unregister() }
    }

    private func unregister() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys = []
    }
}
