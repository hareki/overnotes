import Foundation

/// The edit that turns a completed Markdown trigger into native formatting.
///
/// Notes may draw while an edit is under way, so what matters most is what the note
/// looks like in between.
public enum Conversion: Equatable, Sendable {
    /// Nothing in between: the text changes in a single edit.
    case swap(Swap)
    /// For what a swap cannot do.
    case keys(KeyPlan)

    /// Puts text in the place of the Markdown, in the style that the caret has there.
    public struct Swap: Equatable, Sendable {
        /// The Markdown without its last character, which is still to be typed. In UTF-16
        /// units, relative to the start of the paragraph.
        public let source: Range<Int>
        public let content: String
        /// Switches the style on at the caret, unless it is there already.
        public let command: NotesCommand?
    }

    /// Fails where Markdown is left alone, and where the edit would lose something.
    /// - Parameters:
    ///   - prefix: the paragraph's text up to the caret, without the typed character.
    ///   - text: `prefix` as Accessibility describes it, or nil if Notes fails to.
    ///   - uniformStyle: how a part of `prefix` looks if it looks the same all over.
    public init?(
        _ trigger: MarkdownTrigger, after prefix: String,
        describedAs text: NSAttributedString?, uniformStyle: (Range<Int>) -> StyledRun?
    ) {
        let style = NotesCommand.paragraphStyle(of: text)
        if style == .monostyled { return nil }

        switch trigger {
        // These commands are switches: using them again would remove the style.
        case .paragraph(.checklist) where style == .checklist,
             .paragraph(.blockQuote) where style == .blockQuote:
            self = .keys(KeyPlan(dropping: prefix))
        case .paragraph(let command):
            self = .keys(KeyPlan(dropping: prefix, thenRunning: command))
        case .checkedItem:
            self = .keys(KeyPlan(checkedItemInPlaceOf: prefix))

        case .inline(let inline, let source, let range):
            // In front of the source, the caret takes on the style of the character before.
            let surroundings = max(source.lowerBound - 1, 0)..<source.upperBound
            guard let text else {
                // Without a description, only text in a single style can be put back as it was.
                guard var content = uniformStyle(source) else { return nil }
                content.text = prefix.substring(utf16: range)
                self.init(
                    inline, over: source, in: prefix, content: [content],
                    caretMatchesContent: uniformStyle(surroundings) != nil)
                return
            }
            let inHeading = style?.isHeading == true
            func runs(in range: Range<Int>) -> [StyledRun] {
                StyledRun.runs(in: text.attributedSubstring(from: NSRange(range)), inHeading: inHeading)
            }
            let markdown = runs(in: source)
            self.init(
                inline, over: source, in: prefix, inHeading: inHeading, content: runs(in: range),
                caretMatchesContent: runs(in: surroundings).haveOneStyle,
                endsAsItBegins: [markdown.first, markdown.last].compactMap(\.self).haveOneStyle)
        }
    }

    /// - Parameters:
    ///   - source: the Markdown in `prefix`, in UTF-16 units.
    ///   - inHeading: whether the paragraph is a heading, which is bold by itself.
    ///   - content: the text between the markers, with the styles it already has.
    ///   - caretMatchesContent: whether text typed in front of the source would look
    ///     just like `content`.
    ///   - endsAsItBegins: whether the source has the same style at both ends.
    init?(
        _ style: InlineStyle, over source: Range<Int>, in prefix: String, inHeading: Bool = false,
        content: [StyledRun], caretMatchesContent: Bool = true, endsAsItBegins: Bool = true
    ) {
        let markdown = prefix.substring(utf16: source)
        let text = content.map(\.text).joined()
        // Attachments, mentions and tags would be lost.
        guard let last = markdown.last, last.takesOneKeyPress, !markdown.contains("\u{FFFC}") else { return nil }

        let isNew = content.contains { $0.lacks(style, inHeading: inHeading) }
        if caretMatchesContent, !isNew || style.command != nil {
            self = .swap(Swap(source: source, content: text, command: isNew ? style.command : nil))
            return
        }

        guard markdown.allSatisfy(\.takesOneKeyPress) else { return nil }
        // Only Notes knows which color was picked last, so a new highlight takes its command.
        self = .keys(style == .highlight && isNew
            ? KeyPlan(highlighting: content, inPlaceOf: markdown, typesLastCharacter: !endsAsItBegins)
            : KeyPlan(
                pasting: content.map { $0.adding(style, inHeading: inHeading) }, inPlaceOf: markdown,
                typesLastCharacter: !endsAsItBegins))
    }
}

extension InlineStyle {
    /// The command that switches the style on at the caret, if it has a shortcut in Notes.
    fileprivate var command: NotesCommand? {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .highlight: .highlight
        case .strikethrough, .link: nil
        }
    }
}

extension StyledRun {
    fileprivate func lacks(_ style: InlineStyle, inHeading: Bool) -> Bool {
        switch style {
        case .highlight: highlight == nil
        default: self != adding(style, inHeading: inHeading)
        }
    }

    func adding(_ style: InlineStyle, inHeading: Bool = false) -> StyledRun {
        var run = self
        switch style {
        // Headings are bold by themselves, but italics replace their weight.
        case .bold: run.bold = run.bold || !inHeading
        case .italic:
            run.italic = true
            run.bold = run.bold || inHeading
        case .strikethrough: run.strikethrough = true
        // Its color is not known here.
        case .highlight: break
        case .link(let url): run.link = url
        }
        return run
    }
}

extension [StyledRun] {
    fileprivate var haveOneStyle: Bool {
        allSatisfy { run in
            var run = run
            run.text = self[0].text
            return run == self[0]
        }
    }
}

extension Character {
    /// Whether one press of an arrow key or Forward Delete surely takes in all of it, and
    /// no more. In scripts such as Thai, Hindi and Burmese, Notes counts differently.
    fileprivate var takesOneKeyPress: Bool {
        let categories = unicodeScalars.map(\.properties.generalCategory)
        // A mark on its own belongs to the letter before it.
        return categories.count == 1 ? categories != [.spacingMark] && categories != [.nonspacingMark]
            : !categories.contains(.otherLetter)
    }
}

extension String {
    func substring(utf16 range: Range<Int>) -> String {
        let start = utf16.index(startIndex, offsetBy: range.lowerBound)
        return String(self[start..<utf16.index(start, offsetBy: range.count)])
    }
}
