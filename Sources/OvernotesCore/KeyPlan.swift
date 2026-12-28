public enum Keystroke: Equatable, Sendable {
    /// The key press that completed the trigger, passed on as it came.
    case typed
    case deleteBackward
    case deleteForward
    case moveLeft
    case moveRight
    case selectBackward
    /// The command's keyboard shortcut.
    case command(NotesCommand)
}

/// An edit made of key presses.
///
/// They are meant to be delivered to Notes in one go, because Notes normally works through
/// the key presses it already has before it draws. The exception is a menu command: AppKit
/// draws first and runs it then. So whatever the note looks like when a command arrives
/// does show, and should look like what was there before.
public struct KeyPlan: Equatable, Sendable {
    public struct Paste: Equatable, Sendable {
        public var runs: [StyledRun]
        public var isCheckedItem = false
    }

    public private(set) var keystrokes: [Keystroke]
    /// What the clipboard has to hold when `.command(.paste)` arrives.
    public private(set) var paste: Paste?
    /// How far the edit leaves the caret from where it was, in UTF-16 units.
    public let caretOffset: Int
    /// The most that the note may have grown by the end of the edit, in UTF-16 units. The
    /// caret can pass its final place before, but not in a note this short.
    public let maximumGrowth: Int

    // MARK: Line markers

    // These type the trigger's last character, a space, before anything else. Undo then
    // brings back exactly what was typed.

    /// Drops the marker, and runs the command that it stands for unless the paragraph has
    /// the style already.
    init(dropping marker: String, thenRunning command: NotesCommand? = nil) {
        self.init(marker: marker)
        keystrokes += Array(repeating: .deleteBackward, count: marker.count + 1)
        if let command { keystrokes.append(.command(command)) }
        // On an empty line Block Quote alone leaves the text title-sized.
        if command == .blockQuote { keystrokes.append(.command(.body)) }
    }

    /// "Mark as Checked" ignores an item created in the same breath, so paste an item that
    /// is already checked and drop its placeholder.
    init(checkedItemInPlaceOf marker: String) {
        self.init(marker: marker)
        replace(marker.count + 1, by: [.command(.paste), .deleteBackward])
        paste = Paste(runs: [StyledRun(" ")], isCheckedItem: true)
    }

    private init(marker: String) {
        keystrokes = [.typed]
        caretOffset = -marker.utf16.count
        // Lists, quotes and monostyled text at the end of a note get a line break after them.
        maximumGrowth = 1 - marker.utf16.count
    }

    // MARK: Inline styles

    // These leave out the closing marker's last character, so that it never shows.

    /// - Parameter typesLastCharacter: whether to type it after all. Text typed next takes
    ///   on the style of what is deleted last, which has to be the surrounding one.
    init(pasting runs: [StyledRun], inPlaceOf source: String, typesLastCharacter: Bool) {
        self.init(content: runs, source: source, typesLastCharacter: typesLastCharacter)
        replace(source.count + (typesLastCharacter ? 1 : 0), by: [.command(.paste)])
    }

    /// Keeps the styles that the content has. It has to be selected for that, which shows.
    init(highlighting content: [StyledRun], inPlaceOf source: String, typesLastCharacter: Bool) {
        self.init(content: content, source: source, typesLastCharacter: typesLastCharacter)
        let length = content.map(\.text.count).reduce(0, +)
        replace(
            source.count + (typesLastCharacter ? 1 : 0), by: [.command(.paste)],
            styling: Array(repeating: .selectBackward, count: length) + [.command(.highlight), .moveRight])
    }

    private init(content: [StyledRun], source: String, typesLastCharacter: Bool) {
        keystrokes = typesLastCharacter ? [.typed] : []
        paste = Paste(runs: content)
        caretOffset = content.map(\.text.utf16.count).reduce(0, +) - source.utf16.count
        maximumGrowth = caretOffset
    }

    /// Works in front of the source and then deletes it from there, so that nothing is
    /// selected when a command arrives, and Undo takes a single step.
    /// - Parameters:
    ///   - length: how many characters the source has. Delete and the arrow keys move by
    ///     whole characters, not UTF-16 units.
    ///   - styling: what is left to do with the text that `insertion` puts there.
    private mutating func replace(_ length: Int, by insertion: [Keystroke], styling: [Keystroke] = []) {
        keystrokes += Array(repeating: .moveLeft, count: length)
        keystrokes += insertion
        keystrokes += Array(repeating: .deleteForward, count: length - 1)
        keystrokes += styling
        // Comes last because text typed next takes on the style of what this deletes,
        // instead of the new one.
        keystrokes.append(.deleteForward)
    }
}
