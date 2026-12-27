import AppKit

/// Follows Notes as it opens and quits, and ends Overnotes when it is no longer needed.
///
/// The rule: Overnotes stays while Notes runs or while it has a window of its own open.
@MainActor
final class NotesLifetime {
    /// Notes from the moment it starts, even if it is still launching.
    private(set) var notes: NSRunningApplication?

    private let bundleIdentifier: String
    private let onAttach: (NSRunningApplication) -> Void
    private let onDetach: () -> Void
    private var launching: NSKeyValueObservation?
    private var exit: (any DispatchSourceProcess)?
    private var departure: Task<Void, Never>?

    /// - Parameters:
    ///   - onAttach: Notes has finished launching.
    ///   - onDetach: Notes has quit. Called only after `onAttach`.
    init(
        bundleIdentifier: String = NotesApp.bundleIdentifier,
        onAttach: @escaping (NSRunningApplication) -> Void,
        onDetach: @escaping () -> Void
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.onAttach = onAttach
        self.onDetach = onDetach
    }

    func start() {
        endOtherCopies()
        observe(NSWorkspace.didLaunchApplicationNotification, from: NSWorkspace.shared.notificationCenter) {
            $0.findNotes()
        }
        observe(NSWindow.willCloseNotification, from: .default) { $0.leaveSoon() }
        findNotes()
        leaveSoon(after: .seconds(10))
    }

    /// The newest copy wins: launchd restarts its own for as long as Notes runs.
    private func endOtherCopies() {
        guard let own = Bundle.main.bundleIdentifier else { return }
        for copy in NSRunningApplication.runningApplications(withBundleIdentifier: own) where copy != .current {
            copy.terminate()
        }
    }

    private func observe(
        _ name: Notification.Name, from center: NotificationCenter,
        then act: @escaping @MainActor (NotesLifetime) -> Void
    ) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
    }

    private func findNotes() {
        guard notes == nil,
              let found = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
                  .first(where: { !$0.isTerminated })
        else { return }
        notes = found

        let exit = DispatchSource.makeProcessSource(identifier: found.processIdentifier, eventMask: .exit, queue: .main)
        exit.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.notesQuit() } }
        exit.activate()
        self.exit = exit

        if found.isFinishedLaunching {
            onAttach(found)
        } else {
            launching = found.observe(\.isFinishedLaunching) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.notesFinishedLaunching() }
            }
        }
    }

    private func notesFinishedLaunching() {
        guard launching != nil, let notes else { return }
        launching = nil
        onAttach(notes)
    }

    private func notesQuit() {
        let wasAttached = launching == nil
        launching = nil
        notes = nil
        exit = nil
        if wasAttached { onDetach() }
        leaveSoon()
    }

    /// launchd takes a moment to notice that Notes quit. Leaving before that would
    /// make it start Overnotes again.
    private func leaveSoon(after delay: Duration = .seconds(1.5)) {
        departure?.cancel()
        departure = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            findNotes()
            if notes == nil, !hasOpenWindow { NSApp.terminate(nil) }
        }
    }

    private var hasOpenWindow: Bool {
        NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
    }
}
