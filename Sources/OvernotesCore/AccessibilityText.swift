import AppKit

/// Text of a note with its styles, as Notes describes it.
public struct StyledText {
    /// The style of the paragraph that the text starts in, or nil if it is an unknown one.
    public let paragraph: NotesCommand?
    package let runs: [StyledRun]

    /// - Parameter range: in UTF-16 units.
    func runs(in range: Range<Int>) -> [StyledRun] {
        var end = 0
        return runs.compactMap { run in
            let start = end
            end += run.text.utf16.count
            let part = range.clamped(to: start..<end)
            guard !part.isEmpty else { return nil }
            var run = run
            run.text = run.text.substring(utf16: part.lowerBound - start..<part.upperBound - start)
            return run
        }
    }
}

extension StyledText {
    /// - Parameter text: as Accessibility describes it, with the URL of every link.
    public init(described text: NSAttributedString) {
        self.init(
            paragraph: text.length > 0 ? .paragraphStyle(text.attributes(at: 0, effectiveRange: nil)) : nil,
            runs: text.runs.map { StyledRun($0.text, attributes: $0.attributes) })
    }

    /// For text in block quotes, the only text that Accessibility fails to describe. Notes
    /// gives that away as RTF. Fails if it has a highlight in an unknown color.
    public init?(quoted text: NSAttributedString) {
        let runs = text.runs.map { StyledRun($0.text, rtfAttributes: $0.attributes) }
        guard !runs.contains(nil) else { return nil }
        self.init(paragraph: .blockQuote, runs: runs.compactMap(\.self))
    }
}

extension NSAttributedString {
    /// How much Notes enlarges this text, which Accessibility only tells through the sizes of
    /// its fonts. Nil if none of it is as large as body text, which is a size that no other
    /// style has at any of these zoom levels.
    package var notesZoom: Double? {
        let levels: [Double] = [0.5, 0.75, 5 / 6, 1, 7 / 6, 1.25, 1.5, 5 / 3, 1.75, 2, 2.5, 3]
        return runs.lazy.compactMap { run -> Double? in
            guard let font = run.attributes[.accessibilityFont] as? [String: Any],
                  let size = font["AXFontSize"] as? Double
            else { return nil }
            return levels.first { abs($0 * NoteBody.Paragraph.Style.body.fontSize - size) < 0.01 }
        }.first
    }

    fileprivate var runs: [(text: String, attributes: [Key: Any])] {
        var runs: [(String, [Key: Any])] = []
        enumerateAttributes(in: NSRange(location: 0, length: length)) { attributes, range, _ in
            runs.append((attributedSubstring(from: range).string, attributes))
        }
        return runs
    }
}

extension StyledRun {
    /// Inline styles of text that Notes describes through Accessibility.
    init(_ text: String, attributes: [NSAttributedString.Key: Any]) {
        self.init(text)
        let font = (attributes[.accessibilityFont] as? [String: Any])?["AXFontName"] as? String ?? ""
        italic = font.contains("Italic") || font.contains("Oblique")
        // Headings are set in a bold font without being "bold". Italics replace the heading's
        // own weight, so there bold has to be spelled out.
        let inHeading = NotesCommand.paragraphStyle(attributes)?.isHeading == true
        bold = (font.contains("Bold") || font.contains("Emphasized")) && (!inHeading || italic)
        underline = (attributes[.accessibilityUnderline] as? Int ?? 0) != 0
        strikethrough = attributes[.accessibilityStrikethrough] as? Bool ?? false
        link = attributes[.accessibilityLink] as? URL
        highlight = Highlight(styleName: attributes[.accessibilityStyleName] as? String ?? "")
    }

    /// For text in block quotes, which Notes only gives away as RTF. Fails if it has a
    /// highlight in an unknown color.
    init?(_ text: String, rtfAttributes attributes: [NSAttributedString.Key: Any]) {
        self.init(text)
        let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits ?? []
        bold = traits.contains(.bold)
        italic = traits.contains(.italic)
        underline = (attributes[.underlineStyle] as? Int ?? 0) != 0
        strikethrough = (attributes[.strikethroughStyle] as? Int ?? 0) != 0
        link = attributes[.link] as? URL
        if attributes[.textHighlightStyle] != nil {
            let colors: [NSAttributedString.TextHighlightColorScheme: Highlight] = [
                .purple: .purple, .pink: .pink, .orange: .orange, .mint: .mint, .blue: .blue,
            ]
            guard let scheme = attributes[.textHighlightColorScheme] as? NSAttributedString.TextHighlightColorScheme,
                  let color = colors[scheme]
            else { return nil }
            highlight = color
        }
    }
}

extension NSAttributedString.Key {
    /// The paragraph style's name, then ", <Color> highlight" if highlighted.
    static let accessibilityStyleName = NSAttributedString.Key("AXStyleName")
}

extension StyledRun.Highlight {
    init?(styleName: String) {
        let names: [(String, Self)] = [
            ("Purple", .purple), ("Pink", .pink), ("Orange", .orange), ("Mint", .mint), ("Blue", .blue),
        ]
        guard let match = names.first(where: { styleName.contains("\($0.0) highlight") }) else { return nil }
        self = match.1
    }
}

extension NotesCommand {
    /// The style of the paragraph that text with these attributes is in, or nil if it is an
    /// unknown one.
    fileprivate static func paragraphStyle(_ attributes: [NSAttributedString.Key: Any]) -> NotesCommand? {
        let styleName = attributes[.accessibilityStyleName] as? String ?? ""
        let listPrefix = (attributes[.accessibilityListItemPrefix] as? NSAttributedString)?.string
            ?? attributes[.accessibilityListItemPrefix] as? String ?? ""
        return if listPrefix.isEmpty {
            paragraphStyles.first { styleName.hasPrefix($0.name) }?.command
        } else {
            lists.first { listPrefix.hasPrefix($0.name) }?.command ?? .numberedList
        }
    }

    fileprivate var isHeading: Bool { self == .title || self == .heading || self == .subheading }

    private static let paragraphStyles: [(name: String, command: NotesCommand)] = [
        ("Title", .title), ("Heading", .heading), ("Subheading", .subheading), ("Body", .body),
        ("Fixed width", .monostyled),
    ]
    private static let lists: [(name: String, command: NotesCommand)] = [
        ("checklist", .checklist), ("dash", .dashedList), ("bullet", .bulletedList),
    ]
}
