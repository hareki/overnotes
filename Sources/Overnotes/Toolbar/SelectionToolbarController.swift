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
    private let model = SelectionToolbarModel()
    private var observer: SelectionObserver?
    private var pendingUpdate: Task<Void, Never>?
    private var mouseUpMonitor: Any?
    private var scrollMonitor: Any?
    private lazy var panel = GlassPanel(takesKeyFocus: false, content: SelectionToolbar(model: model))

    init(application: AXUIElement, menu: NotesMenu) {
        self.application = application
        self.menu = menu
        model.perform = { [unowned self] in perform($0) }
    }

    /// Call when Notes becomes the active app.
    func start(pid: pid_t) {
        guard observer == nil else { return }
        observer = SelectionObserver(pid: pid) { [unowned self] in scheduleUpdate() }
        mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [unowned self] _ in
            MainActor.assumeIsolated { scheduleUpdate() }
        }
    }

    /// Call when Notes stops being the active app.
    func stop() {
        observer = nil
        mouseUpMonitor.map(NSEvent.removeMonitor)
        mouseUpMonitor = nil
        pendingUpdate?.cancel()
        hide()
    }

    // MARK: Following the selection

    /// Waits for the selection to settle: it changes several times per key press,
    /// and constantly during a drag.
    private func scheduleUpdate(after delay: Duration = .milliseconds(80)) {
        // Undo selects the text it brings back, which is not a request to format it.
        if Self.isUndoing { return hide() }
        pendingUpdate?.cancel()
        pendingUpdate = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, NSEvent.pressedMouseButtons & 1 == 0 else { return }
            update()
        }
    }

    private func update() {
        guard let editor = NoteEditor(focusedIn: application),
              let selection = editor.selection, !selection.isEmpty,
              let frame = frame(for: selection, in: editor)
        else { return hide() }
        let described = selection.lowerBound..<min(selection.upperBound, selection.lowerBound + Self.describedLength)
        model.styles = SelectionStyles(of: editor.attributedText(in: described))
        panel.setFrame(frame, display: true)
        show()
    }

    private func show() {
        guard !panel.isVisible else { return }
        panel.orderFrontRegardless()
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [unowned self] _ in
            MainActor.assumeIsolated { scheduleUpdate(after: .milliseconds(16)) }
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
        guard let bounds = editor.bounds(of: selection).map(Self.cocoaRect),
              let visible = editor.visibleFrame.map(Self.cocoaRect),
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

    /// Accessibility measures from the top left of the main display, AppKit from its
    /// bottom left.
    private static func cocoaRect(_ rect: CGRect) -> NSRect {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    // MARK: Commands

    private func perform(_ command: NotesCommand) {
        menu.perform(command)
        switch command {
        // Notes opens its own panel at the selection.
        case .showWritingTools, .addLink: hide()
        default: scheduleUpdate()
        }
    }
}
