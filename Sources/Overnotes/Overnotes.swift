import AppKit

@main
struct Overnotes {
    @MainActor
    static func main() {
        if let status = LaunchAgent.runCommand(in: CommandLine.arguments) { exit(status) }

        // Undocumented. Otherwise macOS runs an AutoFill helper of about 13 MB for the search field.
        UserDefaults.standard.register(defaults: ["NSAutoFillHeuristicsEnabled": false])

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
