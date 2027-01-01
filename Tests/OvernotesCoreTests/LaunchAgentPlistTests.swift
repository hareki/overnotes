import Foundation
import Testing
@testable import OvernotesCore

@Suite final class LaunchAgentPlists {
    private let folder = URL.temporaryDirectory.appending(path: "LaunchAgentPlists-\(UUID().uuidString)")
    private let overnotes = URL(filePath: "/Applications/Overnotes.app/Contents/MacOS/Overnotes")
    private var installed: URL { folder.appending(path: "LaunchAgents/agent.plist") }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// A stand-in for Notes. Each one gets new inodes, as after a macOS update.
    private func makeHost() throws -> Bundle {
        let app = folder.appending(path: "\(UUID().uuidString)/Host.app")
        let macOS = app.appending(path: "Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try Data().write(to: macOS.appending(path: "Host"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: macOS.path() + "/Host")
        let info = ["CFBundleIdentifier": "com.example.host", "CFBundleExecutable": "Host"] as NSDictionary
        try info.write(to: app.appending(path: "Contents/Info.plist"))
        return try #require(Bundle(url: app))
    }

    private func inode(_ url: URL?) throws -> UInt64 {
        var info = stat()
        try #require(stat(#require(url).path(), &info) == 0)
        return info.st_ino
    }

    @Test func runsWhileTheHostRuns() throws {
        let host = try makeHost()
        try LaunchAgentPlist(executable: overnotes, host: host).install(at: installed)

        let job = try "application.com.example.host.\(inode(host.bundleURL)).\(inode(host.executableURL))"
        let expected: NSDictionary = [
            "Label": "dev.hareki.overnotes.agent",
            "ProgramArguments": ["/Applications/Overnotes.app/Contents/MacOS/Overnotes"],
            "AssociatedBundleIdentifiers": ["dev.hareki.overnotes"],
            "KeepAlive": ["OtherJobEnabled": [job: true]],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "ThrottleInterval": 2,
            "EnvironmentVariables": ["MallocSpaceEfficient": "1"],
        ]
        #expect(NSDictionary(contentsOf: installed) == expected)
    }

    @Test func repairsAgentThatWaitsForReplacedHost() throws {
        try LaunchAgentPlist(executable: overnotes, host: makeHost()).install(at: installed)
        let updated = try LaunchAgentPlist(executable: overnotes, host: makeHost())
        #expect(try updated.repair(at: installed))
        #expect(try !updated.repair(at: installed))
    }

    @Test func repairNeverCreatesAnAgent() throws {
        #expect(try !LaunchAgentPlist(executable: overnotes, host: makeHost()).repair(at: installed))
        #expect(!FileManager.default.fileExists(atPath: installed.path()))
    }

    @Test func repairLeavesAnotherCopysAgentAlone() throws {
        try LaunchAgentPlist(executable: overnotes, host: makeHost()).install(at: installed)
        let before = try Data(contentsOf: installed)
        let devBuild = URL(filePath: "/tmp/build/Overnotes.app/Contents/MacOS/Overnotes")
        #expect(try !LaunchAgentPlist(executable: devBuild, host: makeHost()).repair(at: installed))
        #expect(try Data(contentsOf: installed) == before)
    }
}
