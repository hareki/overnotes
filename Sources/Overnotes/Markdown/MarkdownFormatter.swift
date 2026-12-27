import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OvernotesCore

/// Replaces Markdown with native formatting the moment its last character is typed.
///
/// That character is held back before Notes sees it, and the whole edit goes out
/// in its place as one batch of key presses. Notes handles queued key presses
/// before it draws, so the note changes in a single step.
final class MarkdownFormatter: @unchecked Sendable {
    private let application: AXUIElement
    private let shortcuts: [NotesCommand: Shortcut]
    private var tap: KeyTap?
    private var recentTyping = RecentTyping()

    init?(pid: pid_t, shortcuts: [NotesCommand: Shortcut]) {
        application = AXUIElementCreateApplication(pid)
        self.shortcuts = shortcuts
        // Typing waits for these answers, so give up early if Notes hangs.
        AXUIElementSetMessagingTimeout(application, 0.25)
        tap = KeyTap(pid: pid) { [unowned self] in verdict(on: $0) }
        if tap == nil { return nil }
    }

    func stop() {
        tap?.invalidate()
        tap = nil
    }

    private func verdict(on keyPress: CGEvent) -> KeyTap.Verdict {
        let isShortcut = !keyPress.flags.isDisjoint(with: [.maskCommand, .maskControl])
        let typed = isShortcut ? nil : keyPress.typedCharacter
        guard let typed, MarkdownTrigger.completers.contains(typed),
              keyPress.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              let line = currentLine()
        else {
            recentTyping.record(typed, at: .uptime)
            return .pass
        }
        guard recentTyping.isReflected(in: line.prefix, at: .uptime) else {
            return .hold(until: { [self] in
                currentLine().map { recentTyping.isReflected(in: $0.prefix, at: .uptime) } ?? true
            }, limit: .milliseconds(250))
        }

        recentTyping.record(typed, at: .uptime)
        guard let trigger = MarkdownTrigger.completed(by: typed, after: line.prefix),
              let conversion = conversion(for: trigger, on: line),
              let replacement = keyPresses(for: conversion, typed: keyPress)
        else { return .pass }

        // What Notes shows from here on is not what was typed.
        recentTyping.record(nil, at: .uptime)
        guard let paste = conversion.paste else { return .replace(with: replacement) }
        guard let length = line.editor.length, let clipboard = BorrowedClipboard(for: paste) else { return .pass }
        return .replaceAndHold(
            with: replacement,
            until: { (line.editor.length ?? length) < length },
            limit: .seconds(2),
            then: clipboard.restore)
    }

    private struct Line {
        let editor: NoteEditor
        let caret: Int
        /// The paragraph's text before the caret.
        let prefix: String
    }

    private func currentLine() -> Line? {
        guard let editor = NoteEditor(focusedIn: application),
              let selection = editor.selection, selection.isEmpty, !editor.isComposing,
              let prefix = editor.paragraphPrefix(upTo: selection.lowerBound)
        else { return nil }
        return Line(editor: editor, caret: selection.lowerBound, prefix: prefix)
    }

    private func conversion(for trigger: MarkdownTrigger, on line: Line) -> Conversion? {
        let prefix = line.prefix
        let start = line.caret - prefix.utf16.count
        // Notes fails to describe block quotes, and only those.
        let attributed = line.editor.attributedText(in: start..<line.caret)
        let paragraph = attributed.map { $0.attributes(at: 0, effectiveRange: nil) }
        let style = paragraph.map(ParagraphDescription.init)
        if style?.isMonostyled == true { return nil }

        switch trigger {
        // These commands are switches: using them again would remove the style.
        case .paragraph(.checklist(checked: false), let marker) where style?.isChecklist == true:
            return Conversion(dropping: marker, after: prefix)
        case .paragraph(.blockQuote, let marker) where style == nil:
            return Conversion(dropping: marker, after: prefix)
        case .paragraph: return Conversion(trigger, after: prefix)

        case .inline(_, let source, let range):
            guard let attributed, let style else {
                return Conversion(trigger, after: prefix, content: [StyledRun(prefix.substring(utf16: range))])
            }
            let marker = attributed.attributes(at: source.lowerBound, effectiveRange: nil)
            let content = attributed.attributedSubstring(from: NSRange(range))
            guard !content.containsAttachments(in: NSRange(location: 0, length: content.length)),
                  !content.string.contains("\u{FFFC}")
            else { return nil }
            return Conversion(
                trigger, after: prefix,
                surrounding: StyledRun("", attributes: marker, inHeading: style.isHeading),
                inHeading: style.isHeading,
                content: StyledRun.runs(in: content, inHeading: style.isHeading))
        }
    }

    private func keyPresses(for conversion: Conversion, typed: CGEvent) -> [CGEvent]? {
        // A private source keeps modifier keys the user is holding out of the batch.
        let source = CGEventSource(stateID: .privateState)
        var events: [CGEvent] = []

        func press(_ keyCode: CGKeyCode, _ flags: CGEventFlags = []) {
            for keyDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: keyDown)
                else { continue }
                event.flags = flags
                events.append(event)
            }
        }

        let arrow: CGEventFlags = [.maskNumericPad, .maskSecondaryFn]
        for keystroke in conversion.keystrokes {
            switch keystroke {
            case .typed: typed.copy().map { events.append($0) }
            case .deleteBackward: press(CGKeyCode(kVK_Delete))
            case .selectBackward: press(CGKeyCode(kVK_LeftArrow), arrow.union(.maskShift))
            case .moveRight: press(CGKeyCode(kVK_RightArrow), arrow)
            case .command(let command):
                guard let shortcut = shortcuts[command] else { return nil }
                press(CGKeyCode(shortcut.keyCode), shortcut.eventFlags)
            }
        }
        return events
    }
}

extension Shortcut {
    fileprivate var eventFlags: CGEventFlags {
        let flags: [(Int, CGEventFlags)] = [
            (cmdKey, .maskCommand), (shiftKey, .maskShift), (optionKey, .maskAlternate), (controlKey, .maskControl),
        ]
        return flags.filter { Int(modifiers) & $0.0 != 0 }.reduce(into: []) { $0.insert($1.1) }
    }
}

extension Duration {
    fileprivate static var uptime: Duration { .nanoseconds(DispatchTime.now().uptimeNanoseconds) }
}

extension CGEvent {
    fileprivate var typedCharacter: Character? {
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        let text = String(utf16CodeUnits: units, count: length)
        return text.count == 1 ? text.first : nil
    }
}
