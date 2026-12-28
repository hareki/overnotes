import ApplicationServices
import Carbon.HIToolbox
import OvernotesCore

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
    private let shortcuts: [NotesCommand: Shortcut]
    private var tap: KeyTap?
    private var recentTyping = RecentTyping()

    init?(pid: pid_t, formatMenu: AXUIElement, shortcuts: [NotesCommand: Shortcut]) {
        application = AXUIElementCreateApplication(pid)
        self.formatMenu = formatMenu
        self.shortcuts = shortcuts
        AXUIElementSetMessagingTimeout(application, Self.patience)
        AXUIElementSetMessagingTimeout(formatMenu, Self.patience)
        tap = KeyTap(pid: pid) { [self] in verdict(on: $0) }
        if tap == nil { return nil }
    }

    func stop() {
        tap?.invalidate()
        tap = nil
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
        guard recentTyping.isReflected(in: line.prefix, at: .now) else {
            return .hold(until: { [self] in
                currentLine().map { recentTyping.isReflected(in: $0.prefix, at: .now) } ?? true
            })
        }

        recentTyping.record(typed, at: .now)
        guard let trigger = MarkdownTrigger.completed(by: character, after: line.prefix),
              let conversion = conversion(for: trigger, on: line),
              let length = line.editor.length,
              let edit = switch conversion {
              case .swap(let swap): self.edit(swap, on: line, length: length, typed: keyPress)
              case .keys(let plan): self.edit(plan, on: line, length: length, typed: keyPress)
              }
        else { return .pass }
        return .replace(edit)
    }

    // MARK: Edits

    /// The screen only ever shows the note before and after: until the text is swapped in
    /// one go, nothing but the caret changes.
    private func edit(
        _ swap: Conversion.Swap, on line: Line, length: Int, typed: CGEvent
    ) -> KeyTap.Step? {
        var keyPresses: [CGEvent] = []
        if let command = swap.command {
            guard let shortcut = shortcuts[command]?.keyPress(from: .withoutHeldKeys) else { return nil }
            keyPresses = [shortcut]
        }
        guard let typed = typed.copy(), let character = typed.typedText,
              let deletion = CGEvent.forwardDelete(from: .withoutHeldKeys)
        else { return nil }
        let start = line.caret - line.prefix.utf16.count + swap.source.lowerBound
        let end = start + swap.content.utf16.count
        // Text typed next takes on the style of what is deleted last. So the last character
        // of the source stays for that, and is normally gone before Notes draws.
        let last = line.prefix.last.map { String($0).utf16.count } ?? 0

        let deleteLast = KeyTap.Step(
            keyPresses: [deletion],
            isDone: { line.editor.selection == end..<end && line.editor.length == length + end - line.caret },
            then: { [self] in finish() })

        /// For when the note or the caret changed in the meantime, or Notes hangs.
        func putBack() -> KeyTap.Step? {
            let growth = (line.editor.length ?? length) - length
            if let caret = line.editor.selection, caret == start..<start || caret == start + growth..<start + growth {
                _ = line.editor.moveCaret(to: line.caret + caret.lowerBound - start)
                return KeyTap.Step(keyPresses: [typed], isDone: { true }, then: { nil })
            }
            // The user has put the caret somewhere else, where it should stay.
            _ = line.editor.replace(line.caret..<line.caret, with: character)
            return nil
        }

        func begin() -> KeyTap.Step? {
            guard line.editor.moveCaret(to: start) else {
                // Notes may get to it all the same, only later.
                _ = line.editor.moveCaret(to: line.caret)
                return nil
            }
            return KeyTap.Step(
                keyPresses: keyPresses,
                isDone: { [self] in swap.command == nil || showsFormatCommand },
                then: { [self] in
                    guard swap.command == nil || showsFormatCommand,
                          line.editor.selection == start..<start, line.editor.length == length
                    else { return putBack() }
                    if line.editor.replace(start..<line.caret - last, with: swap.content) { return deleteLast }
                    // Without an answer in time, the outcome has to tell.
                    return KeyTap.Step(
                        keyPresses: [], isDone: { line.editor.selection == end..<end },
                        then: { line.editor.selection == end..<end ? deleteLast : putBack() })
                })
        }

        guard swap.command != nil, showsFormatCommand else { return begin() }
        // An earlier command would pass for the one that this needs.
        return KeyTap.Step(
            keyPresses: [], isDone: { [self] in !showsFormatCommand },
            then: { [self] in
                let isUnchanged = !showsFormatCommand && line.editor.selection == line.caret..<line.caret
                return (isUnchanged ? begin() : nil)
                    ?? KeyTap.Step(keyPresses: [typed], isDone: { true }, then: { nil })
            })
    }

    private func edit(_ plan: KeyPlan, on line: Line, length: Int, typed: CGEvent) -> KeyTap.Step? {
        guard let keyPresses = keyPresses(for: plan, typed: typed) else { return nil }
        var clipboard: BorrowedClipboard?
        if let paste = plan.paste {
            clipboard = BorrowedClipboard(for: paste)
            guard clipboard != nil else { return nil }
        }
        return KeyTap.Step(
            keyPresses: keyPresses,
            isDone: {
                let caret = line.caret + plan.caretOffset
                guard line.editor.selection == caret..<caret, let newLength = line.editor.length else { return false }
                return newLength <= length + plan.maximumGrowth
            },
            then: { [self] in
                clipboard?.restore()
                return finish()
            })
    }

    private func finish() -> KeyTap.Step? {
        // The line no longer ends with what was typed.
        recentTyping = RecentTyping()
        return nil
    }

    /// Whether a command from the Format menu ran just now. Its title lights up for a
    /// tenth of a second, and Notes answers only once the command is done.
    private var showsFormatCommand: Bool { formatMenu.value(kAXSelectedAttribute) ?? false }

    // MARK: Reading

    private struct Line {
        let editor: NoteEditor
        let caret: Int
        /// The paragraph's text before the caret.
        let prefix: String
    }

    private func currentLine() -> Line? {
        guard let editor = NoteEditor(focusedIn: application) else { return nil }
        AXUIElementSetMessagingTimeout(editor.element, Self.patience)
        guard let selection = editor.selection, selection.isEmpty, !editor.isComposing,
              let prefix = editor.paragraphPrefix(upTo: selection.lowerBound)
        else { return nil }
        return Line(editor: editor, caret: selection.lowerBound, prefix: prefix)
    }

    private func conversion(for trigger: MarkdownTrigger, on line: Line) -> Conversion? {
        let start = line.caret - line.prefix.utf16.count
        return Conversion(
            trigger, after: line.prefix,
            describedAs: line.editor.attributedText(in: start..<line.caret),
            uniformStyle: { line.editor.uniformStyle(of: start + $0.lowerBound..<start + $0.upperBound) })
    }

    private func keyPresses(for plan: KeyPlan, typed: CGEvent) -> [CGEvent]? {
        let source = CGEventSource.withoutHeldKeys
        var events: [CGEvent] = []

        func press(_ keyCode: Int, _ flags: CGEventFlags = []) -> CGEvent? {
            .keyPress(CGKeyCode(keyCode), flags, from: source)
        }

        let arrow: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
        for keystroke in plan.keystrokes {
            let event = switch keystroke {
            case .typed: typed.copy()
            case .deleteBackward: press(kVK_Delete)
            case .deleteForward: CGEvent.forwardDelete(from: source)
            case .moveLeft: press(kVK_LeftArrow, arrow)
            case .moveRight: press(kVK_RightArrow, arrow)
            case .selectBackward: press(kVK_LeftArrow, arrow.union(.maskShift))
            case .command(let command): shortcuts[command]?.keyPress(from: source)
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
