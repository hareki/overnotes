import AppKit
import ApplicationServices
import Observation

/// Whether macOS lets Overnotes control Notes.
@MainActor @Observable
final class NotesAccess {
    private(set) var isAllowed = check()
    @ObservationIgnored private var activation: NotificationCenter.ObservationToken?

    /// Checks again whenever the user switches apps, as they do when they come back
    /// from System Settings: macOS announces no change itself.
    init() {
        let workspace = NSWorkspace.shared
        activation = workspace.notificationCenter.addObserver(of: workspace, for: .didActivateApplication) {
            [weak self] _ in self?.refresh()
        }
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    private func refresh() {
        let isAllowed = Self.check()
        if isAllowed != self.isAllowed { self.isAllowed = isAllowed }
    }

    /// Asks about Notes in particular. `AXIsProcessTrusted` answers yes as soon as
    /// the user may have allowed any app at all.
    private static func check() -> Bool {
        let options = [kAXTrustedCheckOptionTargetBundleIdentifier: NotesApp.bundleIdentifier]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
