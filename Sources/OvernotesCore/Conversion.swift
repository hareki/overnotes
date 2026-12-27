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
/// back exactly what was typed. A conversion that pastes always leaves the note
/// shorter, which tells that Notes has taken the clipboard's content.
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
            let styled = content.map { $0.adding(style) }
            switch style {
            case .bold where !inHeading, .italic where !inHeading:
                replace(source, of: prefix, with: Paste(runs: styled))
                // The caret inherits the new style; switch it off for what follows.
                if style == .bold, !surrounding.bold { keystrokes.append(.command(.bold)) }
                if style == .italic, !surrounding.italic { keystrokes.append(.command(.italic)) }
            case .strikethrough:
                // Strikethrough has no shortcut to switch it off, so the caret
                // picks up the plain style from a placeholder instead.
                var placeholder = surrounding
                placeholder.text = " "
                replace(source, of: prefix, with: Paste(runs: styled + [placeholder]))
                keystrokes.append(.deleteBackward)
            case .bold:
                replace(source, of: prefix, with: Paste(runs: content))
            case .italic:
                // Pasted italics would lose the heading's own weight.
                replace(source, of: prefix, with: Paste(runs: content))
                apply(.italic, to: content)
            case .highlight:
                // Notes' own command applies the highlight color last picked there.
                replace(source, of: prefix, with: Paste(runs: content))
                apply(.highlight, to: content)
            case .link:
                replace(source, of: prefix, with: Paste(runs: styled))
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
