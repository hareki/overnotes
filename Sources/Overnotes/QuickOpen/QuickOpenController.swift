import AppKit
import OvernotesCore

/// Quick Open: a panel over Notes that finds a note or folder and jumps to it.
///
/// Everything it needs, down to the open database, exists only while it shows.
@MainActor
final class QuickOpenController: NSObject, NSWindowDelegate {
    private let preferences: Preferences
    private let database: URL
    private let didOpen: (NoteDestination) async -> Void
    private let openSettings: () -> Void
    private var panel: GlassPanel?
    private var isOpening = false
    private var model: QuickOpenModel?

    /// - Parameters:
    ///   - didOpen: Runs once Notes has been told what to show. The panel keeps the
    ///     keyboard until it returns.
    ///   - openSettings: Runs for the gear button, after the panel closed.
    init(
        preferences: Preferences,
        database: URL = NoteStore.notesDatabase,
        didOpen: @escaping (NoteDestination) async -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.database = database
        self.didOpen = didOpen
        self.openSettings = openSettings
    }

    /// - Parameter openNote: The identifier of the note that Notes shows now. It is
    ///   listed last, so that Return goes back to the note before it.
    func toggle(over screen: NSScreen?, openNote: String?) {
        guard panel == nil else { return close() }
        let model = QuickOpenModel(store: NoteStore(url: database), openNote: openNote) { [weak self] in
            self?.open($0)
        }
        let panel = GlassPanel(takesKeyFocus: true, content: QuickOpenView(
            model: model,
            close: { [weak self] in self?.close() },
            openSettings: { [weak self] in
                self?.close()
                self?.openSettings()
            }))
        panel.delegate = self
        panel.center(over: screen ?? .main)
        panel.isAnimated = preferences.showsAnimations
        panel.appear { panel.makeKeyAndOrderFront(nil) }
        self.panel = panel
        self.model = model
        model.start()
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        isOpening = false
        model?.stop()
        model = nil
        panel.close()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func open(_ destination: NoteDestination) {
        guard let panel, !isOpening else { return }
        isOpening = true
        // Looks closed at once, but catches what is typed before the note appears.
        // Notes would put it into the note it still shows.
        panel.fade(to: 0, over: panel.isAnimated ? 0.12 : 0)
        Task {
            if (try? await NSWorkspace.shared.open(destination.url, configuration: .init())) != nil {
                await didOpen(destination)
            }
            if self.panel === panel { close() }
        }
    }
}

extension NSPanel {
    /// Centers the panel a bit above the middle, where Spotlight sits.
    fileprivate func center(over screen: NSScreen?) {
        guard let screen, let size = contentView?.fittingSize else { return }
        let area = screen.visibleFrame
        let origin = NSPoint(
            x: area.midX - size.width / 2,
            y: area.midY - size.height / 2 + area.height * 0.06)
        setFrame(NSRect(origin: origin, size: size), display: false)
    }
}
