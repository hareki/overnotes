import Foundation

/// The edit that turns a completed Markdown trigger into native formatting.
///
/// Notes may draw while an edit is under way, so what matters most is what the note
/// looks like in between.
public enum Conversion: Equatable, Sendable {
    /// Nothing in between: the text changes in a single edit.
    case swap(Swap)
    /// For links and text in several styles. The Markdown shows as selected for a moment.
    case paste(Paste)
    /// For markers at the start of a line.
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

    /// Pastes styled text over the Markdown.
    public struct Paste: Equatable, Sendable {
        /// As in `Swap`.
        public let source: Range<Int>
        public let content: NotesRichText
        /// Whether to highlight the content afterwards. Only Notes knows which color was
        /// picked last, so that takes its command.
        public let highlights: Bool
        /// Whether to type the last character of the Markdown after all. Text typed next takes
        /// on the style of what is deleted last, which has to be the surrounding one.
        public let typesLastCharacter: Bool
    }

    /// Fails where Markdown is left alone, and where the edit would lose something.
    /// - Parameters:
    ///   - prefix: the paragraph's text up to the caret, without the typed character.
    ///   - text: `prefix` as Notes describes it.
    public init?(_ trigger: MarkdownTrigger, after prefix: String, describedAs text: StyledText) {
        let style = text.paragraph
        if style == .monostyled { return nil }

        // Checklist and Block Quote are switches: using them again would remove the style. In a
        // quote, nothing tells whether this is an item already. After Body it is none.
        let checklist: [NotesCommand] = text.isQuoted ? [.body, .checklist] : style == .checklist ? [] : [.checklist]

        switch trigger {
        case .paragraph(.checklist):
            self = .keys(KeyPlan(dropping: prefix, thenRunning: checklist))
        case .paragraph(.blockQuote) where text.isQuoted:
            self = .keys(KeyPlan(dropping: prefix))
        // On an empty line Block Quote alone leaves the text title-sized.
        case .paragraph(.blockQuote):
            self = .keys(KeyPlan(dropping: prefix, thenRunning: [.blockQuote, .body]))
        case .paragraph(let command):
            self = .keys(KeyPlan(dropping: prefix, thenRunning: [command]))
        case .checkedItem:
            // Another switch.
            self = .keys(text.isChecked == true
                ? KeyPlan(dropping: prefix)
                : KeyPlan(checkingOffItemInPlaceOf: prefix, with: checklist + [.markAsChecked]))

        case .inline(let inline, let source, let range):
            let content = text.runs(in: range), plainContent = prefix.substring(utf16: range)
            // The styles are found by their place in the text, which has to be the same for that.
            guard content.map(\.text).joined() == plainContent else { return nil }
            let markdown = prefix.substring(utf16: source)
            // Forward Delete has to take in the last character, and attachments, mentions and
            // tags would be lost.
            guard let last = markdown.last, last.takesOneKeyPress, !markdown.contains("\u{FFFC}") else { return nil }

            // Headings are bold by themselves.
            let inHeading = style?.isHeading == true
            let isNew = content.contains { $0.lacks(inline, inHeading: inHeading) }
            // In front of the source, the caret takes on the style of the character before.
            let surroundings = max(source.lowerBound - 1, 0)..<source.upperBound
            if text.runs(in: surroundings).haveOneStyle, !isNew || inline.command != nil {
                self = .swap(Swap(source: source, content: plainContent, command: isNew ? inline.command : nil))
            } else {
                // The size on screen depends on the zoom, so the right one is not known, just
                // like some links.
                guard !content.contains(where: { $0.fontSize != nil || $0.hasUnknownLink }) else { return nil }
                let runs = text.runs(in: source)
                self = .paste(Paste(
                    source: source,
                    content: NotesRichText(
                        runs: content.map { $0.adding(inline, inHeading: inHeading) }, paragraph: .init(around: text)),
                    highlights: inline == .highlight && isNew,
                    typesLastCharacter: ![runs.first, runs.last].compactMap(\.self).haveOneStyle))
            }
        }
    }
}

extension NotesRichText.Paragraph {
    /// Nil where text gets the right paragraph by itself. Lists and quotes are such places, as
    /// they always end with a line break, which keeps their style.
    fileprivate init?(around text: StyledText) {
        guard let style = text.paragraph, style.isHeading || (style == .body && text.alignment != .natural) else { return nil }
        self.init(style: style.style, alignment: text.alignment)
    }
}

extension InlineStyle {
    /// The command that switches the style on at the caret. Add Link opens a dialog instead.
    fileprivate var command: NotesCommand? {
        switch self {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .highlight: .highlight
        case .link: nil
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
        // Headings are bold by themselves, but not in a font picked by hand, and italics
        // replace their weight.
        let isBoldAnyway = inHeading && fontName == nil
        switch style {
        case .bold: run.bold = run.bold || !isBoldAnyway
        case .italic:
            run.italic = true
            run.bold = run.bold || isBoldAnyway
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
    /// Whether one press of Forward Delete surely takes in all of it, and no more.
    /// In scripts such as Thai, Hindi and Burmese, Notes counts differently.
    fileprivate var takesOneKeyPress: Bool {
        let categories = unicodeScalars.map(\.properties.generalCategory)
        // A mark on its own belongs to the letter before it.
        return categories.count == 1 ? categories != [.spacingMark] && categories != [.nonspacingMark]
            : !categories.contains(.otherLetter)
    }
}

extension String {
    public func substring(utf16 range: Range<Int>) -> String {
        let start = utf16.index(startIndex, offsetBy: range.lowerBound)
        return String(self[start..<utf16.index(start, offsetBy: range.count)])
    }
}
