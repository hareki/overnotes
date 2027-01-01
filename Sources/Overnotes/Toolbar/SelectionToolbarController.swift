import AppKit
import Carbon.HIToolbox
import OvernotesAccessibility
import OvernotesCore

/// Shows the formatting toolbar above text selected in Notes.
@MainActor
final class SelectionToolbarController {
    private static let gap: CGFloat = 8
    /// Styles are read from the start of the selection only, to stay quick.
    private static let describedLength = 2000

    /// What the toolbar is placed for. It stays where it is until this changes: a command can
    /// make the text wider or wrap it elsewhere, which must not pull the buttons from under
    /// the pointer.
    private struct Placement: Equatable {
        let note: String
        let selection: Range<Int>
        let visibleFrame: NSRect
    }

    private let application: AXUIElement
    private let menu: NotesMenu
    private let preferences: Preferences
    private let model = SelectionToolbarModel()
    private var observer: SelectionObserver?
    private var pendingUpdate: Task<Void, Never>?
    private var placement: Placement?
    /// Hears nothing. macOS leaks about 1 KB and a Mach port each time an app removes its last
    /// global monitor, which `stop` would do whenever the user leaves Notes.
    private let lastingMonitor = NSEvent.addGlobalMonitorForEvents(matching: .tabletProximity) { _ in }
    private var mouseMonitor: Any?
    /// The selection to leave alone until it changes.
    private var dismissed: Range<Int>?
    private var scrollMonitor: Any?
    private lazy var panel = FloatingPanel(
        takesKeyFocus: false,
        castsShadow: false,
        stretch: .bar,
        margin: 44,
        preferences: preferences,
        content: SelectionToolbar(model: model) { [weak self] in self?.perform($0) })

    init(application: AXUIElement, menu: NotesMenu, preferences: Preferences) {
        self.application = application
        self.menu = menu
        self.preferences = preferences
    }

    /// Call when Notes becomes the active app. Returns whether it answered.
    func start() -> Bool {
        if observer != nil { return true }
        observer = SelectionObserver(application: application) { [unowned self] in scheduleUpdate() }
        guard observer != nil else { return false }
        // Reports clicks in Notes, not those on the toolbar itself.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [unowned self] in
            let isDown = $0.type == .leftMouseDown
            MainActor.assumeIsolated { isDown ? hide() : scheduleUpdate() }
        }
        scheduleUpdate()
        return true
    }

    /// Call when Notes stops being the active app.
    func stop() {
        observer = nil
        mouseMonitor.map(NSEvent.removeMonitor)
        mouseMonitor = nil
        pendingUpdate?.cancel()
        hide()
    }

    /// Hides the toolbar until the selection changes.
    func dismiss() {
        guard observer != nil else { return }
        dismissed = NoteEditor(focusedIn: application)?.selection
        hide()
    }

    // MARK: Following the selection

    /// Waits for the selection to settle: it changes several times per key press,
    /// and constantly during a drag.
    private func scheduleUpdate() {
        // Undo selects the text it brings back, which is not a request to format it.
        if Self.isUndoing { return hide() }
        pendingUpdate?.cancel()
        pendingUpdate = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled, NSEvent.pressedMouseButtons & 1 == 0 else { return }
            update()
        }
    }

    private func update() {
        guard let editor = NoteEditor(focusedIn: application), let selection = editor.selection else { return hide() }
        if selection != dismissed { dismissed = nil }
        guard dismissed == nil, !selection.isEmpty, let visibleFrame = editor.visibleFrame,
              let frame = frame(for: selection, in: editor, visibleFrame: visibleFrame)
        else { return hide() }

        let described = selection.prefix(Self.describedLength)
        model.activeCommands = editor.styledText(in: described)?.activeCommands ?? []
        let placement = Placement(note: editor.noteIdentifier, selection: selection, visibleFrame: visibleFrame)
        if !panel.isPresented || placement != self.placement {
            self.placement = placement
            panel.place(at: frame, display: true)
        }
        show()
    }

    private func show() {
        if panel.isPresented { return }
        panel.appear()
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [unowned self] _ in
            // A separate window can only trail behind scrolling text, so wait it out.
            MainActor.assumeIsolated {
                if panel.isPresented { panel.disappear(atOnce: true) }
                scheduleUpdate()
            }
        }
    }

    private func hide() {
        guard scrollMonitor != nil else { return }
        panel.disappear()
        scrollMonitor.map(NSEvent.removeMonitor)
        scrollMonitor = nil
    }

    private static var isUndoing: Bool {
        CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_ANSI_Z))
            && CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
    }

    // MARK: Placement

    /// Above the selection, or below it when there is no room, or at the top of the
    /// visible text when the selection fills it. Nil when it is scrolled away.
    private func frame(for selection: Range<Int>, in editor: NoteEditor, visibleFrame: NSRect) -> NSRect? {
        guard let bounds = editor.bounds(of: selection),
              let visible = Self.usableArea(of: visibleFrame),
              bounds.maxY > visible.minY, bounds.minY < visible.maxY
        else { return nil }

        let bar = panel.contentSize
        let midX = editor.firstLineMidX(of: selection) ?? bounds.midX
        var origin = NSPoint(x: midX - bar.width / 2, y: bounds.maxY + Self.gap)
        if origin.y + bar.height > visible.maxY {
            let below = bounds.minY - Self.gap - bar.height
            origin.y = below >= visible.minY ? below : visible.maxY - Self.gap - bar.height
        }
        origin.x = max(visible.minX + Self.gap, min(origin.x, visible.maxX - Self.gap - bar.width))
        return NSRect(origin: origin, size: bar)
    }

    /// The part of the note that is on screen: a window can hang over an edge.
    private static func usableArea(of frame: NSRect) -> NSRect? {
        NSScreen.showing(frame).map { frame.intersection($0.visibleFrame) }
    }

    // MARK: Commands

    private func perform(_ command: NotesCommand) {
        switch command {
        // Notes opens its own panel at the selection.
        case .showWritingTools, .addLink: dismiss()
        default: scheduleUpdate()
        }
        menu.perform(command)
    }
}
