import Carbon.HIToolbox
import CoreGraphics
import OvernotesCore

extension CGEventSource {
    /// Keeps modifier keys that the user is holding out of the events.
    static var withoutHeldKeys: CGEventSource? { CGEventSource(stateID: .privateState) }
}

extension CGEvent {
    /// A key going down and up again.
    static func keyPress(_ keyCode: CGKeyCode, _ flags: CGEventFlags = [], from source: CGEventSource?) -> [CGEvent] {
        [true, false].compactMap { keyDown in
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
            event?.flags = flags
            return event
        }
    }
}

extension Shortcut {
    func keyPress(from source: CGEventSource?) -> [CGEvent] {
        let flags: [(Int, CGEventFlags)] = [
            (cmdKey, .maskCommand), (shiftKey, .maskShift), (optionKey, .maskAlternate), (controlKey, .maskControl),
        ]
        return CGEvent.keyPress(
            CGKeyCode(keyCode),
            flags.filter { Int(modifiers) & $0.0 != 0 }.reduce(into: []) { $0.insert($1.1) },
            from: source)
    }
}
