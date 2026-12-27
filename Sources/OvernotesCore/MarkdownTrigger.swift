import Foundation

public enum ParagraphStyle: Equatable, Sendable {
    case title, heading, subheading, monostyled, blockQuote
    case checklist(checked: Bool)
}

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
    case paragraph(ParagraphStyle, marker: Range<Int>)
    /// `source` spans the markers and the content, `content` only what stays.
    case inline(InlineStyle, source: Range<Int>, content: Range<Int>)
}

extension MarkdownTrigger {
    /// Whether it is worth looking at the text at all.
    /// - Parameter last: the character before the caret, or nil if unknown.
    public static func canComplete(with typed: Character, after last: Character?) -> Bool {
        switch typed {
        // Typed after every word, but only these end a line marker.
        case " ": last.map { "#]`>".contains($0) } ?? true
        case "*", "~", "=", ")": true
        default: false
        }
    }

    /// - Parameters:
    ///   - typed: the character about to be inserted at the caret.
    ///   - prefix: the paragraph's text from its start up to the caret.
    public static func completed(by typed: Character, after prefix: String) -> MarkdownTrigger? {
        switch typed {
        case " ": lineTrigger(prefix)
        case "*": delimited(prefix, by: "**", as: .bold) ?? delimited(prefix, by: "*", as: .italic)
        case "~": delimited(prefix, by: "~~", as: .strikethrough)
        case "=": delimited(prefix, by: "==", as: .highlight)
        case ")": link(prefix)
        default: nil
        }
    }

    private static func lineTrigger(_ prefix: String) -> MarkdownTrigger? {
        let marker = 0..<prefix.utf16.count
        return switch prefix {
        case "#": .paragraph(.title, marker: marker)
        case "##": .paragraph(.heading, marker: marker)
        case "###": .paragraph(.subheading, marker: marker)
        case "[]", "[ ]": .paragraph(.checklist(checked: false), marker: marker)
        case "[x]", "[X]": .paragraph(.checklist(checked: true), marker: marker)
        case "```": .paragraph(.monostyled, marker: marker)
        case ">": .paragraph(.blockQuote, marker: marker)
        default: nil
        }
    }

    /// Matches `<delimiter>content<delimiter>` where the closing delimiter lacks
    /// only its last character, the one being typed.
    private static func delimited(
        _ prefix: String, by delimiter: String, as style: InlineStyle
    ) -> MarkdownTrigger? {
        let text = Array(prefix.utf16)
        let mark = delimiter.utf16.first!
        let width = delimiter.utf16.count

        let contentEnd = text.count - (width - 1)
        guard contentEnd > 0,
              text[contentEnd...].allSatisfy({ $0 == mark }),
              text[contentEnd - 1] != mark,
              !isSpace(text[contentEnd - 1])
        else { return nil }

        // The nearest run of marks to the left must be exactly the delimiter:
        // in `**a*` the run is two wide, so the `*` being typed next is the first
        // half of a bold closer and must not make `a` italic.
        guard let runEnd = text[..<contentEnd].lastIndex(of: mark).map({ $0 + 1 }) else { return nil }
        let runStart = text[..<runEnd].lastIndex { $0 != mark }.map { $0 + 1 } ?? 0
        guard runEnd - runStart == width, !isSpace(text[runEnd]) else { return nil }
        // After an operand these are operators: `a*b*c`, `(a+b)*c*d`, `f(x)==y`.
        guard runStart == 0 || !endsOperand(text[runStart - 1]) else { return nil }

        return .inline(style, source: runStart..<text.count, content: runEnd..<contentEnd)
    }

    private static func link(_ prefix: String) -> MarkdownTrigger? {
        guard let match = prefix.firstMatch(of: /\[([^\[\]]+)\]\(([^()\s]+(?:\([^()\s]*\)[^()\s]*)*)$/),
              let url = url(from: String(match.2))
        else { return nil }
        let name = match.1
        return .inline(
            .link(url),
            source: offset(of: match.range.lowerBound, in: prefix)..<prefix.utf16.count,
            content: offset(of: name.startIndex, in: prefix)..<offset(of: name.endIndex, in: prefix)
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

    private static func offset(of index: String.Index, in text: String) -> Int {
        text.utf16.distance(from: text.startIndex, to: index)
    }

    private static func isSpace(_ unit: UInt16) -> Bool {
        Unicode.Scalar(unit).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }

    private static func endsOperand(_ unit: UInt16) -> Bool {
        let operandEnds = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ")]}"))
        return Unicode.Scalar(unit).map(operandEnds.contains) ?? false
    }
}
