import Foundation
import OvernotesCore

/// Has launchd start this copy of Overnotes together with Notes.
enum LaunchAgent {
    /// False when the user opened Overnotes by hand.
    static var startedThisProcess: Bool {
        ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == LaunchAgentPlist.label
    }

    /// Runs the command in `arguments`, if there is one, and returns its exit status.
    static func runCommand(in arguments: [String]) -> Int32? {
        do {
            switch arguments.dropFirst().first {
            case "--install-agent": try install()
            case "--uninstall-agent": try uninstall()
            default: return nil
            }
            return EXIT_SUCCESS
        } catch {
            fputs("Overnotes: \(error.localizedDescription)\n", stderr)
            return EXIT_FAILURE
        }
    }

    /// Updates the installed agent after a macOS update replaced Notes. This ends
    /// the running copy, and launchd starts a new one.
    static func repair() throws {
        if try plist().repair(at: url) { try reload() }
    }

    private static let url = URL.libraryDirectory.appending(path: "LaunchAgents/\(LaunchAgentPlist.label).plist")
    private static let domain = "gui/\(getuid())"

    private static func plist() throws -> LaunchAgentPlist {
        try LaunchAgentPlist(executable: Bundle.main.executableURL!, host: NotesApp.bundle)
    }

    private static func install() throws {
        try plist().install(at: url)
        let reloading = try reload()
        reloading.waitUntilExit()
        guard reloading.terminationStatus == EXIT_SUCCESS else { throw LoadingFailed() }
    }

    private static func uninstall() throws {
        let unloading = try shell(#"launchctl bootout "$1/$2" 2>/dev/null"#, domain, LaunchAgentPlist.label)
        unloading.waitUntilExit()
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// The work is left to a shell because `bootout` ends this process if launchd
    /// started it. launchd may still be letting go of the old job when `bootout`
    /// returns, and refuses the new one until then.
    @discardableResult
    private static func reload() throws -> Process {
        try shell(
            """
            launchctl bootout "$1/$2" 2>/dev/null
            for attempt in 1 2 3 4 5; do
                launchctl bootstrap "$1" "$3" && exit 0
                sleep 1
            done
            exit 1
            """,
            domain, LaunchAgentPlist.label, url.path(percentEncoded: false))
    }

    private static func shell(_ script: String, _ arguments: String...) throws -> Process {
        try Process.run(URL(filePath: "/bin/sh"), arguments: ["-c", script, "sh"] + arguments)
    }

    private struct LoadingFailed: LocalizedError {
        var errorDescription: String? { "launchd did not accept the agent." }
    }
}
