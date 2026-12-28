import Carbon.HIToolbox
import CoreGraphics
import OvernotesCore

extension CGEventSource {
    /// Keeps modifier keys that the user is holding out of the events.
    static var withoutHeldKeys: CGEventSource? { CGEventSource(stateID: .privateState) }
}

extension CGEvent {
    /// Only the key going down, which is all that Notes acts on. Every further event in
    /// a batch makes it likelier that Notes draws halfway through.
    static func keyPress(_ keyCode: CGKeyCode, _ flags: CGEventFlags = [], from source: CGEventSource?) -> CGEvent? {
        let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        event?.flags = flags
        return event
    }

    static func arrow(_ keyCode: Int, from source: CGEventSource?) -> CGEvent? {
        keyPress(CGKeyCode(keyCode), [.maskNumericPad, .maskSecondaryFn], from: source)
    }

    static func forwardDelete(from source: CGEventSource?) -> CGEvent? {
        keyPress(CGKeyCode(kVK_ForwardDelete), .maskSecondaryFn, from: source)
    }
}

extension Shortcut {
    func keyPress(from source: CGEventSource?) -> CGEvent? {
        let flags: [(Int, CGEventFlags)] = [
            (cmdKey, .maskCommand), (shiftKey, .maskShift), (optionKey, .maskAlternate), (controlKey, .maskControl),
        ]
        return CGEvent.keyPress(
            CGKeyCode(keyCode),
            flags.filter { Int(modifiers) & $0.0 != 0 }.reduce(into: []) { $0.insert($1.1) },
            from: source)
    }
}
