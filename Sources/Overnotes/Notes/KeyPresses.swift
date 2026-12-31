import Carbon.HIToolbox
import CoreGraphics
import OvernotesCore

extension CGEvent {
    /// Keeps modifier keys that the user is holding out of the events. All of them share it,
    /// because macOS holds on to 16 KB for each private source until the app quits.
    nonisolated(unsafe) private static let privateSource = CGEventSource(stateID: .privateState)

    /// Only the key going down, which is all that Notes acts on. Every further event in
    /// a batch makes it likelier that Notes draws halfway through.
    static func keyPress(_ keyCode: Int, _ flags: CGEventFlags = []) -> CGEvent? {
        let event = CGEvent(keyboardEventSource: privateSource, virtualKey: CGKeyCode(keyCode), keyDown: true)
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
        return CGEvent.keyPress(Int(keyCode), CGEventFlags(flags.filter { Int(modifiers) & $0.0 != 0 }.map(\.1)))
    }
}
