import AppKit
import OvernotesAccessibility
import OvernotesCore
import SwiftUI

/// Quick Open: a panel over Notes that finds a note or folder and jumps to it.
///
/// Everything it needs, down to the open database, exists only while it shows.
@MainActor
final class QuickOpenController: NSObject, NSWindowDelegate {
    /// - Parameters:
    ///   - previousNote: The note that Notes showed before, if any.
    ///   - releaseKeyboard: Closes the panel early.
    typealias DidOpen = @MainActor (
        _ destination: NoteDestination, _ previousNote: String?, _ releaseKeyboard: @escaping @MainActor () -> Void
    ) async -> Void

    private let preferences: Preferences
    private let didOpen: DidOpen
    private let openSettings: () -> Void
    private var panel: FloatingPanel?
    private var model: QuickOpenModel?
    /// The last zoom that Notes showed a note at, for when it does not show one.
    @AppStorage("noteZoom") private var noteZoom = 1.0

    /// - Parameters:
    ///   - didOpen: Runs once Notes has been told what to show. The panel keeps the
    ///     keyboard until it returns, or releases it.
    ///   - openSettings: Runs for the gear button, after the panel closed.
    init(
        preferences: Preferences,
        didOpen: @escaping DidOpen,
        openSettings: @escaping () -> Void
    ) {
        self.preferences = preferences
        self.didOpen = didOpen
        self.openSettings = openSettings
    }

    /// - Parameter openNote: The note that Notes shows now. It is listed last, so that
    ///   Return goes back to the note before it. Finding it takes a while, which closing
    ///   the panel can do without.
    func toggle(over screen: NSScreen?, openNote: @autoclosure () -> NoteEditor?) {
        guard panel == nil else { return close() }
        let openNote = openNote()
        if let zoom = openNote?.zoom { noteZoom = zoom }
        let model = QuickOpenModel(openNote: openNote?.noteIdentifier, noteZoom: noteZoom) { [weak self] in
            self?.open($0)
        }
        model.start()
        let panel = FloatingPanel(
            takesKeyFocus: true, castsShadow: true, stretch: .sheet, margin: 75, preferences: preferences,
            content: QuickOpenView(
                model: model,
                close: { [weak self] in self?.close() },
                openSettings: { [weak self] in
                    self?.close()
                    self?.openSettings()
                }))
        panel.delegate = self
        panel.center(over: screen ?? .main)
        panel.appear()
        self.panel = panel
        self.model = model
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        model?.stop()
        model = nil
        // It stays for a moment, and must not close the next one.
        panel.delegate = nil
        panel.disappear()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func open(_ destination: NoteDestination) {
        guard let panel, panel.isPresented else { return }
        let previousNote = model?.openNote
        let releaseKeyboard = { @MainActor [weak self] in
            if self?.panel === panel { self?.close() }
        }
        // Looks closed at once, but catches what is typed before the note appears.
        // Notes would put it into the note it still shows.
        panel.dissolve()
        Task {
            if (try? await NSWorkspace.shared.open(destination.url, configuration: .init())) != nil {
                await didOpen(destination, previousNote, releaseKeyboard)
            }
            releaseKeyboard()
        }
    }
}

extension FloatingPanel {
    /// Centers the content a bit above the middle, where Spotlight sits.
    fileprivate func center(over screen: NSScreen?) {
        guard let screen else { return }
        let size = contentSize, area = screen.visibleFrame
        let origin = NSPoint(
            x: area.midX - size.width / 2,
            y: area.midY - size.height / 2 + area.height * 0.06)
        place(at: NSRect(origin: origin, size: size), display: false)
    }
}
