/// A command in Notes' menu bar.
public enum NotesCommand: CaseIterable, Sendable {
    case title, heading, subheading, body, monostyled
    case bulletedList, dashedList, numberedList, blockQuote, checklist
    case bold, italic, underline, strikethrough, highlight, addLink
    case alignLeft, alignCenter, justify, alignRight
    case paste, showWritingTools
}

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
        public var paragraph: PastedParagraph?
    }

    public private(set) var keystrokes: [Keystroke]
    /// What the clipboard has to hold when `.command(.paste)` arrives.
    public private(set) var paste: Paste?

    /// - Parameters:
    ///   - prefix: the paragraph's text up to the caret, without the typed character.
    ///   - surrounding: the styles in effect around the trigger.
    ///   - inHeading: whether the paragraph is a heading, which is bold by itself.
    ///   - content: the text between inline markers, with the styles it already has.
    public init(
        _ trigger: MarkdownTrigger, after prefix: String,
        surrounding: StyledRun = StyledRun(""), inHeading: Bool = false, content: [StyledRun] = []
    ) {
        keystrokes = [.typed]

        switch trigger {
        case .paragraph(.checklist(checked: true), let marker):
            // "Mark as Checked" ignores an item created in the same breath, so
            // paste an item that is already checked and drop its placeholder.
            replace(marker, of: prefix, with: Paste(runs: [StyledRun(" ")], paragraph: .init(.checklist, checked: true)))
            keystrokes.append(.deleteBackward)

        case .paragraph(let style, let marker):
            delete(marker, of: prefix)
            keystrokes += Self.commands(for: style).map(Keystroke.command)

        case .inline(let style, let source, _):
            let command: NotesCommand? = switch style {
            // Applies the highlight color last picked in Notes. On highlighted text it
            // would take the highlight away.
            case .highlight where !content.allSatisfy { $0.highlight != nil }: .highlight
            // Pasted italics would lose the heading's own weight.
            case .italic where inHeading: .italic
            default: nil
            }
            if let command {
                replace(source, of: prefix, with: Paste(runs: content))
                apply(command, to: content)
                keystrokes += Self.ending(content.last, in: surrounding, inHeading: inHeading)
            } else {
                // Headings are bold by themselves, so there the markers only go away.
                let runs = style == .bold && inHeading ? content : content.map { $0.adding(style) }
                pasteInline(runs, over: source, of: prefix, surrounding: surrounding, inHeading: inHeading)
            }
        }
    }

    /// Drops the marker from a paragraph that already has the style it asks for.
    public init(dropping marker: Range<Int>, after prefix: String) {
        keystrokes = [.typed]
        delete(marker, of: prefix)
    }

    private static func commands(for style: ParagraphStyle) -> [NotesCommand] {
        switch style {
        case .title: [.title]
        case .heading: [.heading]
        case .subheading: [.subheading]
        case .monostyled: [.monostyled]
        // On an empty line Block Quote alone leaves the text title-sized.
        case .blockQuote: [.blockQuote, .body]
        case .checklist: [.checklist]
        }
    }

    private mutating func delete(_ range: Range<Int>, of prefix: String) {
        keystrokes += Array(repeating: .deleteBackward, count: characters(in: range, of: prefix) + 1)
    }

    private mutating func replace(_ range: Range<Int>, of prefix: String, with paste: Paste) {
        keystrokes += Array(repeating: .selectBackward, count: characters(in: range, of: prefix) + 1)
        keystrokes.append(.command(.paste))
        self.paste = paste
    }

    /// Pastes `runs` so that text typed next is in the surrounding style again,
    /// although the caret inherits the style of the last run.
    private mutating func pasteInline(
        _ runs: [StyledRun], over source: Range<Int>, of prefix: String, surrounding: StyledRun, inHeading: Bool
    ) {
        let last = runs.last
        let cannotBeSwitchedOff = (last?.strikethrough == true && !surrounding.strikethrough)
            || (last?.highlight != nil && surrounding.highlight == nil)
        if cannotBeSwitchedOff {
            // Take the surrounding style from a placeholder. Undo needs one more step.
            var placeholder = surrounding
            placeholder.text = " "
            replace(source, of: prefix, with: Paste(runs: runs + [placeholder]))
            keystrokes.append(.deleteBackward)
        } else {
            replace(source, of: prefix, with: Paste(runs: runs))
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

    /// Arrow keys and Delete move by whole characters, not UTF-16 units.
    private func characters(in range: Range<Int>, of prefix: String) -> Int {
        prefix.substring(utf16: range).count
    }
}

extension StyledRun {
    fileprivate func adding(_ style: InlineStyle) -> StyledRun {
        var run = self
        switch style {
        case .bold: run.bold = true
        case .italic: run.italic = true
        case .strikethrough: run.strikethrough = true
        case .highlight: run.highlight = run.highlight ?? .purple
        case .link(let url): run.link = url
        }
        return run
    }
}

extension String {
    public func substring(utf16 range: Range<Int>) -> String {
        let start = utf16.index(startIndex, offsetBy: range.lowerBound)
        return String(self[start..<utf16.index(start, offsetBy: range.count)])
    }
}
