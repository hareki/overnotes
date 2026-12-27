import AppKit
import ApplicationServices

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "trust" {
    let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    print("AX trusted:", AXIsProcessTrustedWithOptions(options))
}
