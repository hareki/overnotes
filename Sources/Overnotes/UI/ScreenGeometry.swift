import AppKit

extension NSRect {
    /// Accessibility measures from the top left of the main display, AppKit from its
    /// bottom left.
    var flippedForAppKit: NSRect {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(x: minX, y: height - maxY, width: width, height: self.height)
    }
}

extension NSScreen {
    /// The screen that shows the largest part of `frame`.
    static func showing(_ frame: NSRect) -> NSScreen? {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let shared = screen.frame.intersection(frame)
            return shared.width * shared.height
        }
        return screens.max { overlap($0) < overlap($1) }
    }
}
