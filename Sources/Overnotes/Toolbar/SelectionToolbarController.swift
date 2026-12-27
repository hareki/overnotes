import AppKit
import Carbon.HIToolbox
import OvernotesCore

/// Shows the formatting toolbar above text selected in Notes.
@MainActor
final class SelectionToolbarController {
    private static let gap: CGFloat = 8
    /// Styles are read from the start of the selection only, to stay quick.
    private static let describedLength = 2000

    private let application: AXUIElement
    private let menu: NotesMenu
    private let preferences: Preferences
    private let model = SelectionToolbarModel()
    private var observer: SelectionObserver?
    private var pendingUpdate: Task<Void, Never>?
    private var mouseMonitor: Any?
    /// The selection to leave alone until it changes.
    private var dismissed: Range<Int>?
    private var scrollMonitor: Any?
    private var isScrolling = false
    private lazy var panel = GlassPanel(takesKeyFocus: false, content: SelectionToolbar(model: model))

    init(application: AXUIElement, menu: NotesMenu, preferences: Preferences) {
        self.application = application
        self.menu = menu
        self.preferences = preferences
        model.perform = { [unowned self] in perform($0) }
    }

    /// Call when Notes becomes the active app.
    func start(pid: pid_t) {
        guard observer == nil else { return }
        observer = SelectionObserver(pid: pid) { [unowned self] in scheduleUpdate() }
        // Reports clicks in Notes, not those on the toolbar itself.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [unowned self] in
            let isDown = $0.type == .leftMouseDown
            MainActor.assumeIsolated { isDown ? hide() : scheduleUpdate() }
        }
        scheduleUpdate()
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
        guard dismissed == nil, !selection.isEmpty, let frame = frame(for: selection, in: editor) else { return hide() }

        let described = selection.lowerBound..<min(selection.upperBound, selection.lowerBound + Self.describedLength)
        model.styles = SelectionStyles(of: editor.attributedText(in: described))
        panel.setFrame(frame, display: true)
        show()
    }

    private func show() {
        let wasScrolling = isScrolling
        isScrolling = false
        guard !panel.isVisible else {
            if wasScrolling { panel.appear() }
            return
        }
        panel.isAnimated = preferences.showsAnimations
        panel.appear(panel.orderFrontRegardless)
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [unowned self] _ in
            // A separate window can only trail behind scrolling text, so wait it out.
            MainActor.assumeIsolated {
                if !isScrolling { panel.fade(to: 0, over: 0) }
                isScrolling = true
                scheduleUpdate()
            }
        }
    }

    private func hide() {
        guard scrollMonitor != nil else { return }
        panel.orderOut(nil)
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
    private func frame(for selection: Range<Int>, in editor: NoteEditor) -> NSRect? {
        guard let bounds = editor.bounds(of: selection)?.flippedForAppKit,
              let visible = editor.visibleFrame.flatMap(Self.usableArea),
              bounds.maxY > visible.minY, bounds.minY < visible.maxY
        else { return nil }

        let size = panel.contentView!.fittingSize
        let bar = NSSize(width: size.width - 2 * SelectionToolbar.margin, height: size.height - 2 * SelectionToolbar.margin)
        let midX = editor.firstLineMidX(of: selection) ?? bounds.midX
        var origin = NSPoint(x: midX - bar.width / 2, y: bounds.maxY + Self.gap)
        if origin.y + bar.height > visible.maxY {
            let below = bounds.minY - Self.gap - bar.height
            origin.y = below >= visible.minY ? below : visible.maxY - Self.gap - bar.height
        }
        origin.x = max(visible.minX + Self.gap, min(origin.x, visible.maxX - Self.gap - bar.width))
        return NSRect(origin: origin, size: bar).insetBy(dx: -SelectionToolbar.margin, dy: -SelectionToolbar.margin)
    }

    /// The part of the note that is on screen: a window can hang over an edge.
    private static func usableArea(of frame: CGRect) -> NSRect? {
        let frame = frame.flippedForAppKit
        return NSScreen.showing(frame).map { frame.intersection($0.visibleFrame) }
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
