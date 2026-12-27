import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var formatter: MarkdownFormatter?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let notes = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").first
        else { return NSApp.terminate(nil) }
        let menu = NotesMenu(application: AXUIElementCreateApplication(notes.processIdentifier))
        formatter = MarkdownFormatter(pid: notes.processIdentifier, shortcuts: menu.shortcuts())
    }
}
