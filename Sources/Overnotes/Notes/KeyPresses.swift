import Carbon.HIToolbox
import CoreGraphics
import OvernotesCore

extension CGEvent {
    /// Only the key going down, which is all that Notes acts on. Every further event in
    /// a batch makes it likelier that Notes draws halfway through.
    static func keyPress(_ keyCode: Int, _ flags: CGEventFlags = []) -> CGEvent? {
        // Keeps modifier keys that the user is holding out of the event.
        let source = CGEventSource(stateID: .privateState)
        let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true)
        event?.flags = flags
        return event
    }

    static func arrow(_ keyCode: Int) -> CGEvent? {
        keyPress(keyCode, [.maskNumericPad, .maskSecondaryFn])
    }

    static func forwardDelete() -> CGEvent? {
        keyPress(kVK_ForwardDelete, .maskSecondaryFn)
    }
}

extension Shortcut {
    func keyPress() -> CGEvent? {
        let flags: [(Int, CGEventFlags)] = [
            (cmdKey, .maskCommand), (shiftKey, .maskShift), (optionKey, .maskAlternate), (controlKey, .maskControl),
        ]
        return CGEvent.keyPress(
            Int(keyCode), flags.filter { Int(modifiers) & $0.0 != 0 }.reduce(into: []) { $0.insert($1.1) })
    }
}
