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
    /// Typing waits for the answers of Notes, so give up early if it hangs. macOS
    /// switches off a tap that takes a second.
    private static let patience: Float = 0.25

    private let application: AXUIElement
    private let shortcuts: [NotesCommand: Shortcut]
    private var tap: KeyTap?
    private var recentTyping = RecentTyping()

    init?(pid: pid_t, shortcuts: [NotesCommand: Shortcut]) {
        application = AXUIElementCreateApplication(pid)
        self.shortcuts = shortcuts
        AXUIElementSetMessagingTimeout(application, Self.patience)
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
              MarkdownTrigger.canComplete(with: character, after: recentTyping.lastCharacter(at: .uptime)),
              keyPress.getIntegerValueField(.keyboardEventAutorepeat) == 0,
              let line = currentLine()
        else {
            recentTyping.record(typed, at: .uptime)
            return .pass
        }
        guard recentTyping.isReflected(in: line.prefix, at: .uptime) else {
            return .hold(until: { [self] in
                currentLine().map { recentTyping.isReflected(in: $0.prefix, at: .uptime) } ?? true
            })
        }

        recentTyping.record(typed, at: .uptime)
        guard let trigger = MarkdownTrigger.completed(by: character, after: line.prefix),
              let conversion = conversion(for: trigger, on: line),
              let replacement = keyPresses(for: conversion, typed: keyPress)
        else { return .pass }

        var clipboard: BorrowedClipboard?
        if let paste = conversion.paste {
            clipboard = BorrowedClipboard(for: paste)
            guard clipboard != nil else { return .pass }
        }
        return .replace(
            with: replacement,
            until: { [self] in currentLine().map { !$0.prefix.hasPrefix(line.prefix) } ?? false },
            then: { [self] in
                clipboard?.restore()
                // The line no longer ends with what was typed.
                recentTyping = RecentTyping()
            })
    }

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
            let text = prefix.substring(utf16: range)
            // Attachments, mentions and tags would be lost.
            guard !text.contains("\u{FFFC}") else { return nil }
            guard let attributed, let style else {
                // Without a description, only plain content can be put back as it was.
                let absolute = start + source.lowerBound..<start + source.upperBound
                guard line.editor.isUniform(absolute) else { return nil }
                return Conversion(trigger, after: prefix, content: [StyledRun(text)])
            }
            let marker = attributed.attributes(at: source.lowerBound, effectiveRange: nil)
            return Conversion(
                trigger, after: prefix,
                surrounding: StyledRun("", attributes: marker, inHeading: style.isHeading),
                inHeading: style.isHeading,
                content: StyledRun.runs(
                    in: attributed.attributedSubstring(from: NSRange(range)), inHeading: style.isHeading))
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
    fileprivate var typedText: String? {
        var length = 0
        // Input tools can send a whole syllable at once.
        var units = [UniChar](repeating: 0, count: 32)
        keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return length > 0 ? String(utf16CodeUnits: units, count: length) : nil
    }
}
