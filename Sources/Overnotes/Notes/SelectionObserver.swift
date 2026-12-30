import ApplicationServices
import OvernotesAccessibility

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

    /// Fails while Notes is too busy to answer, such as right after it opened.
    init?(application: AXUIElement, onChange: @escaping () -> Void) {
        self.onChange = onChange
        let created = AXObserverCreate(application.pid, { _, _, _, context in
            let observer = Unmanaged<SelectionObserver>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { observer.onChange() }
        }, &observer)
        guard created == .success else { return nil }

        let context = Unmanaged.passUnretained(self).toOpaque()
        for notification in Self.notifications {
            let added = AXObserverAddNotification(observer, application, notification as CFString, context)
            guard added == .success || added == .notificationUnsupported else { return nil }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    isolated deinit {
        guard let observer else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
