import Foundation

public enum InlineStyle: Equatable, Sendable {
    case bold, italic, strikethrough, highlight
    case link(URL)
}

/// A Markdown construct that the character being typed completes.
///
/// Notes itself takes care of `* `, `- `, `1. ` and `--- `.
///
/// Every range is in UTF-16 units, relative to the start of the paragraph, and
/// describes the text as it is *before* the typed character is inserted.
public enum MarkdownTrigger: Equatable, Sendable {
    /// The style that a marker at the start of the paragraph asks for. Nothing but
    /// the marker comes before the caret.
    case paragraph(NotesCommand)
    /// A checklist item that is checked off, for which Notes has no single command.
    case checkedItem
    /// `source` spans the markers and the content, `content` only what stays.
    case inline(InlineStyle, source: Range<Int>, content: Range<Int>)
}

extension MarkdownTrigger {
    /// Whether it is worth looking at the text at all.
    /// - Parameter last: the character before the caret, or nil if unknown.
    public static func canComplete(with typed: Character, after last: Character?) -> Bool {
        // Typed after every word, but only these end a line marker.
        if typed == " ", let last { return lineMarkerEnds.contains(last) }
        return completions[typed] != nil
    }

    /// - Parameters:
    ///   - typed: the character about to be inserted at the caret.
    ///   - prefix: the paragraph's text from its start up to the caret.
    public static func completed(by typed: Character, after prefix: String) -> MarkdownTrigger? {
        completions[typed]?(prefix)
    }

    /// What each character can complete, given the text before it.
    private static let completions: [Character: @Sendable (String) -> MarkdownTrigger?] = [
        " ": { lineMarkers[$0] },
        "*": { delimited($0, by: "**", as: .bold) ?? delimited($0, by: "*", as: .italic) },
        "~": { delimited($0, by: "~~", as: .strikethrough) },
        "`": { delimited($0, by: "`", as: .highlight) },
        ")": link,
    ]

    private static let lineMarkers: [String: MarkdownTrigger] = [
        "#": .paragraph(.title), "##": .paragraph(.heading), "###": .paragraph(.subheading),
        "[]": .paragraph(.checklist), "[ ]": .paragraph(.checklist), "[x]": .checkedItem, "[X]": .checkedItem,
        "```": .paragraph(.monostyled), ">": .paragraph(.blockQuote),
    ]
    private static let lineMarkerEnds = Set(lineMarkers.keys.compactMap(\.last))

    /// Matches `<delimiter>content<delimiter>` where the closing delimiter lacks
    /// only its last character, the one being typed.
    private static func delimited(
        _ prefix: String, by delimiter: String, as style: InlineStyle
    ) -> MarkdownTrigger? {
        // Character by character, because emoji such as *️⃣ begin with a plain mark.
        let text = Array(prefix)
        let mark = delimiter.first!
        let width = delimiter.count

        let contentEnd = text.count - (width - 1)
        guard contentEnd > 0,
              text[contentEnd...].allSatisfy({ $0 == mark }),
              text[contentEnd - 1] != mark,
              !text[contentEnd - 1].isWhitespace
        else { return nil }

        // The nearest run of marks to the left must be exactly the delimiter:
        // in `**a*` the run is two wide, so the `*` being typed next is the first
        // half of a bold closer and must not make `a` italic.
        guard let runEnd = text[..<contentEnd].lastIndex(of: mark).map({ $0 + 1 }) else { return nil }
        let runStart = text[..<runEnd].lastIndex { $0 != mark }.map { $0 + 1 } ?? 0
        guard runEnd - runStart == width, !text[runEnd].isWhitespace else { return nil }
        // After an operand these are operators: `a*b*c`, `(a+b)*c*d`.
        guard runStart == 0 || !endsOperand(text[runStart - 1]) else { return nil }

        func offset(_ index: Int) -> Int { text[..<index].reduce(0) { $0 + $1.utf16.count } }
        return .inline(style, source: offset(runStart)..<prefix.utf16.count, content: offset(runEnd)..<offset(contentEnd))
    }

    private static func link(_ prefix: String) -> MarkdownTrigger? {
        guard let match = prefix.firstMatch(of: /\[([^\[\]]+)\]\(([^()\s]+(?:\([^()\s]*\)[^()\s]*)*)$/),
              let url = url(from: String(match.2))
        else { return nil }
        // `![name](url)` is an image, and `a[i](b.c)` is code.
        if let last = prefix[..<match.range.lowerBound].last, last == "!" || endsOperand(last) { return nil }
        let name = match.1
        return .inline(
            .link(url),
            source: match.range.lowerBound.utf16Offset(in: prefix)..<prefix.utf16.count,
            content: name.startIndex.utf16Offset(in: prefix)..<name.endIndex.utf16Offset(in: prefix)
        )
    }

    private static func url(from text: String) -> URL? {
        // In `a.dev:8080` the host would pass for a scheme.
        if let url = URL(string: text), let scheme = url.scheme, !scheme.contains("."), scheme != "localhost" {
            return url
        }
        guard text.contains("."), !text.hasPrefix(".") else { return nil }
        return URL(string: "https://" + text)
    }

    private static func endsOperand(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || ")]}".contains(character)
    }
}
