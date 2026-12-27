import AppKit

/// The icon in the menu bar. A click opens Settings.
@MainActor
final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let openSettings: () -> Void

    init(openSettings: @escaping () -> Void) {
        self.openSettings = openSettings
        super.init()
        let image = Bundle.main.image(forResource: "MenuBarIconTemplate")
        image?.accessibilityDescription = "Overnotes Settings"
        item.button?.image = image
        item.button?.target = self
        item.button?.action = #selector(click)
    }

    @objc private func click() { openSettings() }
}
