import AppKit
import Observation
import OvernotesAccessibility

/// Whether macOS lets Overnotes control Notes.
@MainActor @Observable
final class NotesAccess {
    private(set) var isAllowed = NotesApp.allowsControl
    @ObservationIgnored private var activation: NSKeyValueObservation?

    /// Checks again whenever the user switches apps, as they do when they come back
    /// from System Settings: macOS announces no change itself.
    init() {
        activation = NSWorkspace.shared.observeFrontmostApp { [weak self] in
            self?.isAllowed = NotesApp.allowsControl
        }
    }
}
