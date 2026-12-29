import AppKit

/// Copies of Overnotes that were running before this one. launchd starts its own
/// when Notes opens, even if the user has already opened Overnotes by hand.
@MainActor
enum OtherCopies {
    /// Quits them and returns once they are gone, because they hold the shortcuts
    /// until then. The newest copy wins: launchd restarts its own for as long as
    /// Notes runs.
    ///
    /// - Returns: Whether one had Settings open, for this copy to open it again.
    static func quit() async -> Bool {
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)
            .filter { $0 != .current }
        let hadSettingsOpen = copies.contains(where: hasOpenWindow)
        for copy in copies { copy.terminate() }

        let patience = ContinuousClock.now + .seconds(3)
        while !copies.allSatisfy(\.isTerminated) {
            if .now > patience { copies.forEach { $0.forceTerminate() } }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return hadSettingsOpen
    }

    /// Panels float above the normal level, so only Settings counts.
    private static func hasOpenWindow(_ copy: NSRunningApplication) -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        return windows.contains {
            $0[kCGWindowOwnerPID] as? pid_t == copy.processIdentifier
                && $0[kCGWindowLayer] as? Int == NSWindow.Level.normal.rawValue
        }
    }
}
