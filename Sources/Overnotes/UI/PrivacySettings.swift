import AppKit

/// A list in System Settings > Privacy & Security.
enum PrivacySettings: String {
    case accessibility = "Privacy_Accessibility"
    case fullDiskAccess = "Privacy_AllFiles"

    func open() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(rawValue)")!)
    }
}
