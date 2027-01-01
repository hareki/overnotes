import AppKit
import ApplicationServices

package enum NotesApp {
    package static let bundleIdentifier = "com.apple.Notes"
    package static let bundle = Bundle(path: "/System/Applications/Notes.app")!

    package static var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first { !$0.isTerminated }
    }

    /// Whether macOS lets this app control Notes. Asks about Notes in particular:
    /// `AXIsProcessTrusted` answers yes as soon as the user may have allowed any app at all.
    package static var allowsControl: Bool {
        let options = [kAXTrustedCheckOptionTargetBundleIdentifier: bundleIdentifier]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
