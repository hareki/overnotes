import Foundation

/// The launchd agent that runs Overnotes for as long as another app, Notes, runs.
///
/// launchd runs every app as a job named after the inodes of its bundle and its
/// executable. A macOS update replaces both files, and an agent still waiting for
/// the old name never starts again, hence `repair`.
public struct LaunchAgentPlist {
    public static let label = "dev.hareki.overnotes.agent"

    private static let programKey = "ProgramArguments"

    private let contents: NSDictionary

    public init(executable: URL, host: Bundle) throws {
        contents = [
            "Label": Self.label,
            Self.programKey: [executable.path(percentEncoded: false)],
            "AssociatedBundleIdentifiers": ["dev.hareki.overnotes"],
            "KeepAlive": ["OtherJobEnabled": [try Self.jobLabel(of: host): true]],
            // Without this, nothing would run after a macOS update to repair the job label.
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "ThrottleInterval": 2,
        ]
    }

    public func install(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
            .write(to: url, options: .atomic)
    }

    /// Rewrites an outdated agent and returns whether it had to. Never creates one,
    /// and never touches one that starts another copy of Overnotes.
    public func repair(at url: URL) throws -> Bool {
        guard let installed = NSDictionary(contentsOf: url),
              installed[Self.programKey] as? [String] == contents[Self.programKey] as? [String],
              installed != contents
        else { return false }
        try install(at: url)
        return true
    }

    private static func jobLabel(of app: Bundle) throws -> String {
        guard let identifier = app.bundleIdentifier, let executable = app.executableURL else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: app.bundlePath])
        }
        return try "application.\(identifier).\(inode(of: app.bundleURL)).\(inode(of: executable))"
    }

    private static func inode(of url: URL) throws -> UInt64 {
        let path = url.path(percentEncoded: false)
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        guard let inode = attributes[.systemFileNumber] as? UInt64 else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: path])
        }
        return inode
    }
}
