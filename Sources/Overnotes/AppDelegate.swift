import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var formatter: MarkdownFormatter?
    private var toolbar: SelectionToolbarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let notes = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").first
        else { return NSApp.terminate(nil) }
        let application = AXUIElementCreateApplication(notes.processIdentifier)
        let menu = NotesMenu(application: application)
        formatter = MarkdownFormatter(pid: notes.processIdentifier, shortcuts: menu.shortcuts())
        toolbar = SelectionToolbarController(application: application, menu: menu)
        toolbar?.start(pid: notes.processIdentifier)
    }
}
