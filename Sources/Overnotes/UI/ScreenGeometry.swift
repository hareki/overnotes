import AppKit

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
