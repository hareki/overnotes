import ApplicationServices
import Carbon.HIToolbox
import OvernotesAccessibility
import OvernotesCore
import Synchronization

/// Replaces Markdown with native formatting the moment its last character is typed.
///
/// That character is held back before Notes sees it, and an edit planned by `Conversion`
/// takes its place.
final class MarkdownFormatter: @unchecked Sendable {
    /// Typing waits for the answers of Notes, so give up early if it hangs. macOS
    /// switches off a tap that takes a second.
    private static let patience: Float = 0.25

    private let application: AXUIElement
    private let formatMenu: AXUIElement
    /// The menu item, because this command has no shortcut in Notes.
    private let strikethrough: AXUIElement
    private let fontMenu: AXUIElement?
    private let currentShortcuts: Mutex<[NotesCommand: Shortcut]>
    private var tap: KeyTap?
    private var recentTyping = RecentTyping()

    init?(pid: pid_t, formatMenu: AXUIElement, strikethrough: AXUIElement, shortcuts: [NotesCommand: Shortcut]) {
        application = AXUIElementCreateApplication(pid)
        self.formatMenu = formatMenu
        self.strikethrough = strikethrough
        fontMenu = strikethrough.parent
        currentShortcuts = Mutex(shortcuts)
        for element in [application, formatMenu, strikethrough, fontMenu] { element?.limitWaiting(to: Self.patience) }
        tap = KeyTap(pid: pid) { [self] in verdict(on: $0) }
        if tap == nil { return nil }
    }

    func stop() {
        tap?.invalidate()
        tap = nil
    }

    /// The keys for the commands of Notes. A new formatter in place of this one would not know
    /// about the key presses that it holds.
    var shortcuts: [NotesCommand: Shortcut] {
        get { currentShortcuts.withLock { $0 } }
        set { currentShortcuts.withLock { $0 = newValue } }
    }

    private func verdict(on keyPress: CGEvent) -> KeyTap.Verdict {
        let isShortcut = !keyPress.flags.isDisjoint(with: [.maskCommand, .maskControl])
        let typed = isShortcut ? nil : keyPress.typedText
        guard let typed, let character = typed.first, typed.count == 1,
              MarkdownTrigger.canComplete(with: character, after: recentTyping.lastCharacter(at: .now)),
              keyPress.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              let line = currentLine()
        else {
            recentTyping.record(typed, at: .now)
            return .pass
        }
        if line.isComposing {
            recentTyping.record(typed, at: .now)
            // Line markers have no words in them.
            guard character != " ", let keyPress = keyPress.copy() else { return .pass }
            return .replace(edit(afterComposing: character, with: keyPress))
        }
        guard recentTyping.isReflected(in: line.prefix, at: .now) else {
            return .hold(until: { [self] in
                currentLine().map { $0.isComposing || recentTyping.isReflected(in: $0.prefix, at: .now) } ?? true
            })
        }

        recentTyping.record(typed, at: .now)
        guard let keyPress = keyPress.copy(), let edit = edit(on: line, completedBy: character, typed: keyPress)
        else { return .pass }
        return .replace(edit)
    }

    // MARK: Edits

    /// Leaves the key press to the input method, which ends the word it is composing with it, or
    /// makes something else of it. Until the line ends with the character, it may only have
    /// changed through an earlier key press.
    private func edit(afterComposing character: Character, with keyPress: CGEvent) -> KeyTap.Step {
        let deadline = SuspendingClock.now + .milliseconds(200)
        func finishedLine() -> Line? {
            currentLine().flatMap { !$0.isComposing && $0.prefix.last == character ? $0 : nil }
        }
        return KeyTap.Step(
            keyPresses: [keyPress],
            isDone: { finishedLine() != nil || .now > deadline },
            then: { [self] _ in
                // The line has a word where the keys typed letters and marks.
                recentTyping = RecentTyping()
                guard var line = finishedLine() else { return nil }
                line.prefix.removeLast()
                line.caret -= character.utf16.count
                return edit(on: line, completedBy: character, typed: nil)
            })
    }

    /// - Parameters:
    ///   - line: The line up to the character that completes the Markdown.
    ///   - typed: The key press for that character, or nil if it is in the note already.
    private func edit(on line: Line, completedBy character: Character, typed: CGEvent?) -> KeyTap.Step? {
        guard let trigger = MarkdownTrigger.completed(by: character, after: line.prefix),
              let conversion = conversion(for: trigger, on: line), let length = line.editor.length
        else { return nil }
        func markdown(_ source: Range<Int>, contentLength: Int) -> InlineMarkdown {
            InlineMarkdown(
                editor: line.editor, start: line.start + source.lowerBound,
                text: line.prefix.substring(utf16: source) + (typed == nil ? String(character) : ""),
                contentLength: contentLength, noteLength: length, typed: typed)
        }
        return switch conversion {
        case .swap(let swap):
            edit(swap, of: markdown(swap.source, contentLength: swap.content.utf16.count))
        case .paste(let paste):
            edit(paste, of: markdown(paste.source, contentLength: paste.content.text.utf16.count))
        case .keys(let plan):
            typed.flatMap { edit(plan, on: line, length: length, typed: $0) }
        }
    }

    /// Inline Markdown in front of the caret, which is to give way to its content. Positions
    /// are in the note, in UTF-16 units.
    private struct InlineMarkdown {
        let editor: NoteEditor
        let start: Int
        var text: String
        let contentLength: Int
        /// How long the note is with the Markdown.
        var noteLength: Int
        /// The key press that completes the Markdown, unless it is in the note already.
        var typed: CGEvent?

        var caret: Int { start + text.utf16.count }
        /// All but the last character. Text typed next takes on the style of what is deleted
        /// last, so that one stays until the end.
        var body: Range<Int> { start..<start + String(text.dropLast()).utf16.count }
        /// Where the content is once it has taken the place of the body.
        var content: Range<Int> { start..<start + contentLength }

        var isInPlace: Bool { editor.caret == caret && editor.length == noteLength }
        var isReplaced: Bool {
            editor.caret == content.upperBound && editor.length == noteLength - text.utf16.count + contentLength
        }

        /// For when the note or the caret changed in the meantime, or Notes hangs.
        func putBack() -> KeyTap.Step? {
            let growth = (editor.length ?? noteLength) - noteLength
            if let caret = editor.caret, caret == start || caret == start + growth {
                _ = editor.moveCaret(to: self.caret + caret - start)
                return typed.map { KeyTap.Step(keyPresses: [$0]) }
            }
            // The user has put the caret somewhere else, where it should stay.
            if let character = typed?.typedText { _ = editor.replace(caret..<caret, with: character) }
            return nil
        }

        /// For when `range` has taken the place of the body, but not as it should.
        func putBack(inPlaceOf range: Range<Int>) -> KeyTap.Step? {
            _ = editor.replace(range, with: String(text.dropLast()))
            _ = editor.moveCaret(to: start)
            return putBack()
        }
    }

    /// The screen only ever shows the note before and after: until the text is swapped in
    /// one go, nothing but the caret changes.
    private func edit(_ swap: Conversion.Swap, of markdown: InlineMarkdown) -> KeyTap.Step? {
        let shortcut = swap.command.flatMap { shortcuts[$0]?.keyPress() }
        let usesMenuItem = swap.command == .strikethrough && shortcut == nil
        guard swap.command == nil || shortcut != nil || usesMenuItem,
              let deletion = CGEvent.forwardDelete()
        else { return nil }
        let editor = markdown.editor, start = markdown.start, end = markdown.content.upperBound

        func finishSwap() -> KeyTap.Step? {
            // The first character tells, and is the same style throughout even in a heading,
            // where emoji are not bold.
            let first = start..<start + String(swap.content.prefix(1)).utf16.count
            if usesMenuItem, editor.styledText(in: first)?.runs.first?.strikethrough == false {
                return markdown.putBack(inPlaceOf: markdown.content)
            }
            // Normally happens before Notes draws.
            return KeyTap.Step(
                keyPresses: [deletion], isDone: { markdown.isReplaced }, then: { [self] _ in finish() })
        }

        func begin() -> KeyTap.Step? {
            guard editor.moveCaret(to: start) else {
                // Notes may get to it all the same, only later.
                _ = editor.moveCaret(to: markdown.caret)
                return nil
            }
            if usesMenuItem { _ = strikethrough.press() }
            return KeyTap.Step(
                keyPresses: shortcut.map { [$0] } ?? [],
                // After a press, Notes runs the command before it answers the next request.
                isDone: { [self] in shortcut == nil ? editor.selection != nil : showsFormatCommand },
                then: { isDone in
                    guard isDone, editor.caret == start, editor.length == markdown.noteLength
                    else { return markdown.putBack() }
                    if editor.replace(markdown.body, with: swap.content) { return finishSwap() }
                    // Without an answer in time, the outcome has to tell.
                    return KeyTap.Step(
                        isDone: { editor.caret == end },
                        then: { $0 ? finishSwap() : markdown.putBack() })
                })
        }

        func isReady() -> Bool {
            if usesMenuItem { return canStrikethrough }
            // An earlier command would pass for the one that this needs.
            return shortcut == nil || !showsFormatCommand
        }
        if isReady() { return begin() }
        return KeyTap.Step(
            isDone: isReady,
            then: { isDone in
                (isDone && markdown.isInPlace ? begin() : nil) ?? markdown.typed.map { KeyTap.Step(keyPresses: [$0]) }
            })
    }

    /// The Markdown is selected in one go for this, however long it is. Notes draws that
    /// before it pastes.
    private func edit(_ paste: Conversion.Paste, of markdown: InlineMarkdown) -> KeyTap.Step? {
        let highlighting = paste.highlights ? shortcuts[.highlight]?.keyPress() : nil
        guard !paste.highlights || highlighting != nil,
              let pasting = shortcuts[.paste]?.keyPress(),
              let moveRight = CGEvent.arrow(kVK_RightArrow),
              let deletion = CGEvent.forwardDelete()
        else { return nil }
        let editor = markdown.editor

        func begin(with markdown: InlineMarkdown, _ clipboard: BorrowedClipboard) -> KeyTap.Step? {
            let start = markdown.start, end = markdown.content.upperBound

            func finishPaste() -> KeyTap.Step? {
                clipboard.restore()
                // If pasting did nothing, the deletion took the selected text.
                if editor.caret == start, editor.length == markdown.noteLength - markdown.body.count {
                    return markdown.putBack(inPlaceOf: start..<start)
                }
                if editor.selection == markdown.body {
                    _ = editor.moveCaret(to: start)
                    return markdown.putBack()
                }
                return finish()
            }

            guard editor.select(markdown.body) else {
                // Notes may get to it all the same, only later.
                _ = editor.moveCaret(to: markdown.caret)
                clipboard.restore()
                return nil
            }
            func closing(_ keyPresses: [CGEvent]) -> KeyTap.Step {
                KeyTap.Step(keyPresses: keyPresses, isDone: { markdown.isReplaced }, then: { _ in finishPaste() })
            }
            guard let highlighting else { return closing([pasting, deletion]) }
            let highlight = closing([highlighting, moveRight, deletion])
            return KeyTap.Step(
                keyPresses: [pasting], isDone: { editor.caret == end },
                then: { isDone in
                    guard isDone else { return finishPaste() }
                    if editor.select(markdown.content) { return highlight }
                    // Without an answer in time, the outcome has to tell.
                    return KeyTap.Step(
                        isDone: { editor.selection == markdown.content },
                        then: { $0 ? highlight : finishPaste() })
                })
        }

        return borrowClipboard(
            for: paste.content, in: editor, caret: markdown.caret, length: markdown.noteLength, typing: markdown.typed
        ) { clipboard in
            guard paste.typesLastCharacter, let typed = markdown.typed, let character = typed.typedText
            else { return begin(with: markdown, clipboard) ?? markdown.typed.map { KeyTap.Step(keyPresses: [$0]) } }
            var complete = markdown
            complete.text += character
            complete.noteLength += character.utf16.count
            complete.typed = nil
            return KeyTap.Step(
                keyPresses: [typed], isDone: { [complete] in complete.isInPlace },
                then: { [complete] isDone in
                    if isDone { return begin(with: complete, clipboard) }
                    clipboard.restore()
                    return nil
                })
        }
    }

    /// Goes on with `edit` once `content` is on the clipboard.
    /// - Parameters:
    ///   - caret: Where the edit expects the caret, in a note of this `length`.
    ///   - typed: The key press that the edit takes the place of. It is typed after all if the
    ///     clipboard is not to be had soon, or if the note or the caret changed in the meantime.
    private func borrowClipboard(
        for content: NotesRichText, in editor: NoteEditor, caret: Int, length: Int, typing typed: CGEvent?,
        then edit: @escaping (BorrowedClipboard) -> KeyTap.Step?
    ) -> KeyTap.Step {
        let request = ClipboardRequest()
        return KeyTap.Step(
            isDone: { request.isAnswered },
            then: { _ in
                let growth = (editor.length ?? length) - length, selection = editor.selection
                if growth == 0, selection == caret..<caret, let clipboard = request.borrow(for: content) {
                    return edit(clipboard)
                }
                guard let typed else { return nil }
                // The user has put the caret somewhere else, where it should stay.
                if let selection, selection != caret + growth..<caret + growth, let character = typed.typedText {
                    _ = editor.replace(caret..<caret, with: character)
                    return nil
                }
                return KeyTap.Step(keyPresses: [typed])
            })
    }

    private func edit(_ plan: KeyPlan, on line: Line, length: Int, typed: CGEvent) -> KeyTap.Step? {
        guard let keyPresses = keyPresses(for: plan, typed: typed) else { return nil }
        let editor = line.editor
        func press(_ clipboard: BorrowedClipboard?) -> KeyTap.Step {
            KeyTap.Step(
                keyPresses: keyPresses,
                isDone: {
                    guard let caret = editor.caret else { return false }
                    return plan.isDone(caretMoved: caret - line.caret, growth: editor.length.map { $0 - length })
                },
                then: { [self] _ in
                    clipboard?.restore()
                    return finish()
                })
        }
        guard let item = plan.checkedItem else { return press(nil) }
        return borrowClipboard(for: item, in: editor, caret: line.caret, length: length, typing: typed, then: press)
    }

    private func finish() -> KeyTap.Step? {
        // The line no longer ends with what was typed.
        recentTyping = RecentTyping()
        return nil
    }

    /// Whether the menu item works. It may still be dimmed from when the focus was elsewhere,
    /// and then takes a press without doing anything. Listing its menu makes Notes bring it up
    /// to date, a moment later.
    private var canStrikethrough: Bool {
        _ = fontMenu?.children
        return strikethrough.value(kAXEnabledAttribute) ?? false
    }

    /// Whether a command from the Format menu ran just now. Its title lights up for a
    /// tenth of a second, and Notes answers only once the command is done.
    private var showsFormatCommand: Bool { formatMenu.value(kAXSelectedAttribute) ?? false }

    // MARK: Reading

    private struct Line {
        let editor: NoteEditor
        /// Whether an input method is still composing the word at the caret.
        let isComposing: Bool
        var caret: Int
        /// The paragraph's text before the caret.
        var prefix: String
        /// Where `prefix` starts in the note. The ranges in a `Conversion` are relative to it.
        var start: Int { caret - prefix.utf16.count }
    }

    private func currentLine() -> Line? {
        guard let editor = NoteEditor(focusedIn: application, patience: Self.patience),
              let caret = editor.caret, let prefix = editor.paragraphPrefix(upTo: caret)
        else { return nil }
        return Line(editor: editor, isComposing: editor.isComposing, caret: caret, prefix: prefix)
    }

    private func conversion(for trigger: MarkdownTrigger, on line: Line) -> Conversion? {
        line.editor.styledText(in: line.start..<line.caret).flatMap {
            Conversion(trigger, after: line.prefix, describedAs: $0)
        }
    }

    private func keyPresses(for plan: KeyPlan, typed: CGEvent) -> [CGEvent]? {
        var events: [CGEvent] = []

        for keystroke in plan.keystrokes {
            let event: CGEvent? = switch keystroke {
            case .typed: typed
            case .deleteBackward: CGEvent.keyPress(kVK_Delete)
            case .deleteForward: CGEvent.forwardDelete()
            case .moveLeft: CGEvent.arrow(kVK_LeftArrow)
            case .command(let command): shortcuts[command]?.keyPress()
            }
            guard let event else { return nil }
            events.append(event)
        }
        return events
    }
}

extension CGEvent {
    fileprivate var typedText: String? {
        var length = 0
        // Input tools can send a whole syllable at once.
        var units = [UniChar](repeating: 0, count: 32)
        keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return length > 0 ? String(utf16CodeUnits: units, count: length) : nil
    }
}
