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
    /// The menu item, because this command has no shortcut in Notes.
    private let strikethrough: AXUIElement
    private let fontMenu: AXUIElement?
    private let shortcuts: [NotesCommand: Shortcut]
    private var tap: KeyTap?
    private var recentTyping = RecentTyping()

    init?(pid: pid_t, formatMenu: AXUIElement, strikethrough: AXUIElement, shortcuts: [NotesCommand: Shortcut]) {
        application = AXUIElementCreateApplication(pid)
        self.formatMenu = formatMenu
        self.strikethrough = strikethrough
        fontMenu = strikethrough.value(kAXParentAttribute)
        self.shortcuts = shortcuts
        AXUIElementSetMessagingTimeout(application, Self.patience)
        for element in [formatMenu, strikethrough, fontMenu].compactMap(\.self) {
            AXUIElementSetMessagingTimeout(element, Self.patience)
        }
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
              let edit = edit(for: conversion, on: line, typed: keyPress)
        else { return .pass }
        return .replace(edit)
    }

    // MARK: Edits

    private func edit(for conversion: Conversion, on line: Line, typed: CGEvent) -> KeyTap.Step? {
        guard let length = line.editor.length, let typed = typed.copy() else { return nil }
        func markdown(_ source: Range<Int>, contentLength: Int) -> InlineMarkdown {
            InlineMarkdown(
                editor: line.editor, start: line.caret - line.prefix.utf16.count + source.lowerBound,
                text: line.prefix.substring(utf16: source), contentLength: contentLength, noteLength: length, typed: typed)
        }
        return switch conversion {
        case .swap(let swap):
            edit(swap, of: markdown(swap.source, contentLength: swap.content.utf16.count))
        case .paste(let paste):
            edit(paste, of: markdown(paste.source, contentLength: paste.content.map(\.text.utf16.count).reduce(0, +)))
        case .keys(let plan):
            edit(plan, on: line, length: length, typed: typed)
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

        var isInPlace: Bool { editor.selection == caret..<caret && editor.length == noteLength }
        var isReplaced: Bool {
            editor.selection == content.upperBound..<content.upperBound
                && editor.length == noteLength - text.utf16.count + contentLength
        }

        /// For when the note or the caret changed in the meantime, or Notes hangs.
        func putBack() -> KeyTap.Step? {
            let growth = (editor.length ?? noteLength) - noteLength
            if let caret = editor.selection, caret == start..<start || caret == start + growth..<start + growth {
                _ = editor.moveCaret(to: self.caret + caret.lowerBound - start)
                return typed.map { KeyTap.Step(keyPresses: [$0], isDone: { true }, then: { nil }) }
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
        let shortcut = swap.command.flatMap { shortcuts[$0]?.keyPress(from: .withoutHeldKeys) }
        let usesMenuItem = swap.command == .strikethrough && shortcut == nil
        guard swap.command == nil || shortcut != nil || usesMenuItem,
              let deletion = CGEvent.forwardDelete(from: .withoutHeldKeys)
        else { return nil }
        let editor = markdown.editor, start = markdown.start, end = markdown.content.upperBound

        func finishSwap() -> KeyTap.Step? {
            // The first character tells, and is the same style throughout even in a heading,
            // where emoji are not bold.
            let first = start..<start + String(swap.content.prefix(1)).utf16.count
            if usesMenuItem, editor.uniformStyle(of: first)?.strikethrough == false {
                return markdown.putBack(inPlaceOf: markdown.content)
            }
            // Normally happens before Notes draws.
            return KeyTap.Step(
                keyPresses: [deletion], isDone: { markdown.isReplaced }, then: { [self] in finish() })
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
                then: { [self] in
                    guard shortcut == nil || showsFormatCommand,
                          editor.selection == start..<start, editor.length == markdown.noteLength
                    else { return markdown.putBack() }
                    if editor.replace(markdown.body, with: swap.content) { return finishSwap() }
                    // Without an answer in time, the outcome has to tell.
                    return KeyTap.Step(
                        keyPresses: [], isDone: { editor.selection == end..<end },
                        then: { editor.selection == end..<end ? finishSwap() : markdown.putBack() })
                })
        }

        func isReady() -> Bool {
            if usesMenuItem { return canStrikethrough }
            // An earlier command would pass for the one that this needs.
            return shortcut == nil || !showsFormatCommand
        }
        if isReady() { return begin() }
        return KeyTap.Step(
            keyPresses: [], isDone: isReady,
            then: { (isReady() && markdown.isInPlace ? begin() : nil) ?? markdown.typed.map {
                KeyTap.Step(keyPresses: [$0], isDone: { true }, then: { nil })
            } })
    }

    /// The Markdown is selected in one go for this, however long it is. Notes draws that
    /// before it pastes.
    private func edit(_ paste: Conversion.Paste, of markdown: InlineMarkdown) -> KeyTap.Step? {
        let source = CGEventSource.withoutHeldKeys
        let highlighting = paste.highlights ? shortcuts[.highlight]?.keyPress(from: source) : nil
        guard !paste.highlights || highlighting != nil,
              let pasting = shortcuts[.paste]?.keyPress(from: source),
              let moveRight = CGEvent.arrow(kVK_RightArrow, from: source),
              let deletion = CGEvent.forwardDelete(from: source),
              let clipboard = BorrowedClipboard(holding: paste.content, as: paste.heading)
        else { return nil }
        let editor = markdown.editor

        func begin(with markdown: InlineMarkdown) -> KeyTap.Step? {
            let start = markdown.start, end = markdown.content.upperBound

            func finishPaste() -> KeyTap.Step? {
                clipboard.restore()
                // If pasting did nothing, the deletion took the selected text.
                if editor.selection == start..<start, editor.length == markdown.noteLength - markdown.body.count {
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
            guard let highlighting else {
                return KeyTap.Step(
                    keyPresses: [pasting, deletion], isDone: { markdown.isReplaced }, then: finishPaste)
            }
            let highlight = KeyTap.Step(
                keyPresses: [highlighting, moveRight, deletion], isDone: { markdown.isReplaced }, then: finishPaste)
            return KeyTap.Step(
                keyPresses: [pasting], isDone: { editor.selection == end..<end },
                then: {
                    guard editor.selection == end..<end else { return finishPaste() }
                    if editor.select(markdown.content) { return highlight }
                    // Without an answer in time, the outcome has to tell.
                    return KeyTap.Step(
                        keyPresses: [], isDone: { editor.selection == markdown.content },
                        then: { editor.selection == markdown.content ? highlight : finishPaste() })
                })
        }

        guard paste.typesLastCharacter, let typed = markdown.typed, let character = typed.typedText
        else { return begin(with: markdown) }
        var complete = markdown
        complete.text += character
        complete.noteLength += character.utf16.count
        complete.typed = nil
        return KeyTap.Step(
            keyPresses: [typed], isDone: { [complete] in complete.isInPlace },
            then: { [complete] in
                if complete.isInPlace { return begin(with: complete) }
                clipboard.restore()
                return nil
            })
    }

    private func edit(_ plan: KeyPlan, on line: Line, length: Int, typed: CGEvent) -> KeyTap.Step? {
        guard let keyPresses = keyPresses(for: plan, typed: typed) else { return nil }
        var clipboard: BorrowedClipboard?
        if let item = plan.checkedItem {
            clipboard = BorrowedClipboard(holding: [item], as: .checkedItem)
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

        for keystroke in plan.keystrokes {
            let event = switch keystroke {
            case .typed: typed.copy()
            case .deleteBackward: CGEvent.keyPress(CGKeyCode(kVK_Delete), from: source)
            case .deleteForward: CGEvent.forwardDelete(from: source)
            case .moveLeft: CGEvent.arrow(kVK_LeftArrow, from: source)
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
