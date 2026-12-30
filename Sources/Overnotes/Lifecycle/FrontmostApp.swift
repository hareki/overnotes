import AppKit

extension NSWorkspace {
    /// Calls `onChange` whenever another app has become `frontmostApplication`. The
    /// notification `didActivateApplication` can come before that property changes, and
    /// whoever reads it then still finds the app before.
    func observeFrontmostApp(_ onChange: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
        observe(\.frontmostApplication) { _, _ in MainActor.assumeIsolated(onChange) }
    }
}
