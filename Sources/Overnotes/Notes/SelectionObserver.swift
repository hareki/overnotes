import ApplicationServices

/// Reports when the selection, the focus or a window changes in Notes. Text edits
/// show up here too, since they move the caret.
@MainActor
final class SelectionObserver {
    private static let notifications = [
        kAXSelectedTextChangedNotification, kAXFocusedUIElementChangedNotification,
        kAXFocusedWindowChangedNotification, kAXWindowMovedNotification, kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification,
    ]

    private let onChange: () -> Void
    private var observer: AXObserver!

    init?(pid: pid_t, onChange: @escaping () -> Void) {
        self.onChange = onChange
        let created = AXObserverCreate(pid, { _, _, _, context in
            let observer = Unmanaged<SelectionObserver>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { observer.onChange() }
        }, &observer)
        guard created == .success else { return nil }

        let application = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for notification in Self.notifications {
            AXObserverAddNotification(observer, application, notification as CFString, context)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    isolated deinit {
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
