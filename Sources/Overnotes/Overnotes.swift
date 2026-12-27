import AppKit

@main
struct Overnotes {
    @MainActor
    static func main() {
        if let status = LaunchAgent.runCommand(in: CommandLine.arguments) { exit(status) }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}
