public enum Keystroke: Equatable, Sendable {
    /// The key press that completed the trigger, passed on as it came.
    case typed
    case deleteBackward
    case deleteForward
    case moveLeft
    /// The command's keyboard shortcut.
    case command(NotesCommand)
}

/// An edit made of key presses, for a marker at the start of a line.
///
/// They are meant to be delivered to Notes in one go, because Notes normally works through
/// the key presses it already has before it draws. The exception is a menu command: AppKit
/// draws first and runs it then. So whatever the note looks like when a command arrives
/// does show, and should look like what was there before.
///
/// They type the trigger's last character, a space, before anything else. Undo then brings
/// back exactly what was typed.
public struct KeyPlan: Equatable, Sendable {
    public private(set) var keystrokes: [Keystroke] = [.typed]
    /// The checked item that the clipboard has to hold when `.command(.paste)` arrives.
    public private(set) var checkedItem: StyledRun?
    /// How far the edit leaves the caret from where it was, in UTF-16 units.
    private let caretOffset: Int

    /// Drops the marker, and runs the command that it stands for unless the paragraph has
    /// the style already.
    init(dropping marker: String, thenRunning command: NotesCommand? = nil) {
        caretOffset = -marker.utf16.count
        keystrokes += Array(repeating: .deleteBackward, count: marker.count + 1)
        if let command { keystrokes.append(.command(command)) }
        // On an empty line Block Quote alone leaves the text title-sized.
        if command == .blockQuote { keystrokes.append(.command(.body)) }
    }

    /// "Mark as Checked" ignores an item created in the same breath, so paste an item that
    /// is already checked and drop its placeholder. That happens in front of the marker, so
    /// that nothing is selected when the command arrives.
    init(checkedItemInPlaceOf marker: String) {
        caretOffset = -marker.utf16.count
        keystrokes += Array(repeating: .moveLeft, count: marker.count + 1)
        keystrokes += [.command(.paste), .deleteBackward]
        keystrokes += Array(repeating: .deleteForward, count: marker.count + 1)
        checkedItem = StyledRun(" ")
    }

    /// Whether the edit has come to its end.
    /// - Parameters:
    ///   - caretMoved: how far the caret is from where it was, in UTF-16 units.
    ///   - growth: how much longer the note is than before, in UTF-16 units, or nil if unknown.
    ///     Asked for only once the caret is in its final place.
    public func isDone(caretMoved: Int, growth: @autoclosure () -> Int?) -> Bool {
        guard caretMoved == caretOffset, let growth = growth() else { return false }
        // The caret can pass its final place before, but not in a note this short. Lists, quotes
        // and monostyled text at the end of a note get a line break after them.
        return growth <= caretOffset + 1
    }
}
