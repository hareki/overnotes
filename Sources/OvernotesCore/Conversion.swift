import Foundation

public enum Keystroke: Equatable, Sendable {
    /// The key press that completed the trigger, passed on as it came.
    case typed
    case deleteBackward
    case selectBackward
    case moveRight
    /// The command's keyboard shortcut.
    case command(NotesCommand)
}

/// The edit that turns a completed Markdown trigger into native formatting.
///
/// The keystrokes are meant to be delivered to Notes in one go: Notes works
/// through queued events before it draws again, so none of the steps show.
///
/// Every conversion types the trigger's last character first. Undo then brings
/// back exactly what was typed.
public struct Conversion: Equatable, Sendable {
    public struct Paste: Equatable, Sendable {
        public var runs: [StyledRun]
        public var isCheckedItem = false
    }

    public private(set) var keystrokes: [Keystroke]
    /// What the clipboard has to hold when `.command(.paste)` arrives.
    public private(set) var paste: Paste?

    /// Fails where Markdown is left alone, and where the edit would lose something.
    /// - Parameters:
    ///   - prefix: the paragraph's text up to the caret, without the typed character.
    ///   - text: `prefix` as Accessibility describes it, or nil if Notes fails to.
    ///   - isUniform: whether a part of `prefix` looks the same all over.
    public init?(
        _ trigger: MarkdownTrigger, after prefix: String,
        describedAs text: NSAttributedString?, isUniform: (Range<Int>) -> Bool
    ) {
        let paragraph = ParagraphDescription(of: text)
        if paragraph.style == .monostyled { return nil }

        switch trigger {
        // These commands are switches: using them again would remove the style.
        case .paragraph(.checklist) where paragraph.style == .checklist,
             .paragraph(.blockQuote) where paragraph.style == .blockQuote:
            self.init(dropping: prefix)
        case .paragraph, .checkedItem:
            self.init(trigger, after: prefix)

        case .inline(_, let source, let range):
            let content = prefix.substring(utf16: range)
            // Attachments, mentions and tags would be lost.
            guard !content.contains("\u{FFFC}") else { return nil }
            guard let text else {
                // Without a description, only plain content can be put back as it was.
                guard isUniform(source) else { return nil }
                self.init(trigger, after: prefix, content: [StyledRun(content)])
                return
            }
            let marker = text.attributes(at: source.lowerBound, effectiveRange: nil)
            self.init(
                trigger, after: prefix,
                surrounding: StyledRun("", attributes: marker, inHeading: paragraph.isHeading),
                inHeading: paragraph.isHeading,
                content: StyledRun.runs(
                    in: text.attributedSubstring(from: NSRange(range)), inHeading: paragraph.isHeading))
        }
    }

    /// - Parameters:
    ///   - prefix: the paragraph's text up to the caret, without the typed character.
    ///   - surrounding: the styles in effect around the trigger.
    ///   - inHeading: whether the paragraph is a heading, which is bold by itself.
    ///   - content: the text between inline markers, with the styles it already has.
    init(
        _ trigger: MarkdownTrigger, after prefix: String,
        surrounding: StyledRun = StyledRun(""), inHeading: Bool = false, content: [StyledRun] = []
    ) {
        keystrokes = [.typed]

        switch trigger {
        case .checkedItem:
            // "Mark as Checked" ignores an item created in the same breath, so
            // paste an item that is already checked and drop its placeholder.
            replace(prefix, with: Paste(runs: [StyledRun(" ")], isCheckedItem: true))
            keystrokes.append(.deleteBackward)

        case .paragraph(let command):
            delete(prefix)
            keystrokes.append(.command(command))
            // On an empty line Block Quote alone leaves the text title-sized.
            if command == .blockQuote { keystrokes.append(.command(.body)) }

        case .inline(let style, let range, _):
            let source = prefix.substring(utf16: range)
            let command: NotesCommand? = switch style {
            // Applies the highlight color last picked in Notes. On highlighted text it
            // would take the highlight away.
            case .highlight where !content.allSatisfy { $0.highlight != nil }: .highlight
            // Pasted italics would lose the heading's own weight.
            case .italic where inHeading: .italic
            default: nil
            }
            if let command {
                replace(source, with: Paste(runs: content))
                apply(command, to: content)
                keystrokes += Self.ending(content.last, in: surrounding, inHeading: inHeading)
            } else {
                // Headings are bold by themselves, so there the markers only go away.
                let runs = style == .bold && inHeading ? content : content.map { $0.adding(style) }
                pasteInline(runs, over: source, surrounding: surrounding, inHeading: inHeading)
            }
        }
    }

    /// Drops the marker from a paragraph that already has the style it asks for.
    private init(dropping marker: String) {
        keystrokes = [.typed]
        delete(marker)
    }

    /// Delete and the arrow keys move by whole characters, not UTF-16 units. One more
    /// press takes in the character just typed.
    private mutating func delete(_ source: String) {
        keystrokes += Array(repeating: .deleteBackward, count: source.count + 1)
    }

    private mutating func replace(_ source: String, with paste: Paste) {
        keystrokes += Array(repeating: .selectBackward, count: source.count + 1)
        keystrokes.append(.command(.paste))
        self.paste = paste
    }

    /// Pastes `runs` so that text typed next is in the surrounding style again,
    /// although the caret inherits the style of the last run.
    private mutating func pasteInline(
        _ runs: [StyledRun], over source: String, surrounding: StyledRun, inHeading: Bool
    ) {
        let last = runs.last
        let cannotBeSwitchedOff = (last?.strikethrough == true && !surrounding.strikethrough)
            || (last?.highlight != nil && surrounding.highlight == nil)
        if cannotBeSwitchedOff {
            // Take the surrounding style from a placeholder. Undo needs one more step.
            var placeholder = surrounding
            placeholder.text = " "
            replace(source, with: Paste(runs: runs + [placeholder]))
            keystrokes.append(.deleteBackward)
        } else {
            replace(source, with: Paste(runs: runs))
            keystrokes += Self.ending(last, in: surrounding, inHeading: inHeading)
        }
    }

    /// The shortcuts that switch off what the caret inherits from `run`.
    private static func ending(_ run: StyledRun?, in surrounding: StyledRun, inHeading: Bool) -> [Keystroke] {
        guard let run else { return [] }
        var commands: [NotesCommand] = []
        if run.bold, !surrounding.bold, !inHeading { commands.append(.bold) }
        if run.italic, !surrounding.italic { commands.append(.italic) }
        if run.underline, !surrounding.underline { commands.append(.underline) }
        return commands.map(Keystroke.command)
    }

    /// Runs `command` on the content just pasted, then switches it off at the caret.
    private mutating func apply(_ command: NotesCommand, to content: [StyledRun]) {
        keystrokes += Array(repeating: .selectBackward, count: content.map(\.text).joined().count)
        keystrokes += [.command(command), .moveRight, .command(command)]
    }
}

extension StyledRun {
    func adding(_ style: InlineStyle) -> StyledRun {
        var run = self
        switch style {
        case .bold: run.bold = true
        case .italic: run.italic = true
        case .strikethrough: run.strikethrough = true
        // Only text that is highlighted already gets here, and it keeps its color.
        case .highlight: break
        case .link(let url): run.link = url
        }
        return run
    }
}

extension String {
    func substring(utf16 range: Range<Int>) -> String {
        let start = utf16.index(startIndex, offsetBy: range.lowerBound)
        return String(self[start..<utf16.index(start, offsetBy: range.count)])
    }
}
