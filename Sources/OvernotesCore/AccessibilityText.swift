import AppKit

/// Text of a note with its styles, as Notes describes it.
public struct StyledText {
    /// The style of the paragraph that the text starts in, or nil if it is an unknown one.
    public let paragraph: NotesCommand?
    var alignment = NoteBody.Paragraph.Alignment.natural
    /// Whether that paragraph is in a block quote. Of the styles there, only Monostyled is known.
    public var isQuoted = false
    /// Whether that paragraph is a checklist item that is checked off, or nil if it is no item.
    public var isChecked: Bool?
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
        let start = text.length > 0 ? text.attributes(at: 0, effectiveRange: nil) : [:]
        let runs = text.runs, fonts = runs.map { DrawnFont($0.text, attributes: $0.attributes) }.picked
        // The numbers are not those of `NSTextAlignment`, which has right and center swapped.
        let alignments: [Int: NoteBody.Paragraph.Alignment] = [1: .right, 2: .center, 3: .justified]
        self.init(
            paragraph: .paragraphStyle(start),
            alignment: (start[.accessibilityAlignment] as? Int).flatMap { alignments[$0] } ?? .natural,
            isChecked: NotesCommand.listPrefix(start).flatMap { $0.hasPrefix("checklist") ? $0.hasSuffix(" completed") : nil },
            runs: zip(runs, fonts).map { StyledRun($0.text, attributes: $0.attributes, font: $1) })
    }

    /// For text in block quotes, the only text that Accessibility fails to describe. Notes
    /// gives that away as RTF. Fails if it has a highlight in an unknown color.
    public init?(quoted text: NSAttributedString) {
        let fonts = text.runs.map { DrawnFont($0.text, rtfAttributes: $0.attributes) }.picked
        let runs = zip(text.runs, fonts).map { StyledRun($0.text, rtfAttributes: $0.attributes, font: $1) }
        guard !runs.contains(nil) else { return nil }
        // Another font stands in for characters that this one lacks, such as emoji.
        let start = (text.string as NSString).paragraphRange(for: NSRange(location: 0, length: 0))
        let isCode = text.attributedSubstring(from: start).runs.contains {
            ($0.attributes[.font] as? NSFont)?.fontName.hasPrefix(".AppleSystemUIFontMonospaced") == true
        }
        self.init(paragraph: isCode ? .monostyled : nil, isQuoted: true, runs: runs.compactMap(\.self))
    }
}

extension NSAttributedString {
    /// How much Notes enlarges this text, which Accessibility only tells through the sizes of
    /// its fonts. Nil if none of it is as large as body text, which is a size that no other
    /// style has at any of these zoom levels.
    package var notesZoom: Double? {
        runs.lazy.compactMap { run -> Double? in
            guard let font = run.attributes[.accessibilityFont] as? [String: Any],
                  let size = font["AXFontSize"] as? Double
            else { return nil }
            return NoteBody.Paragraph.Style.body.zoom(at: size)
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

extension DrawnFont {
    fileprivate init(_ text: String, attributes: [NSAttributedString.Key: Any]) {
        let font = attributes[.accessibilityFont] as? [String: Any], name = font?["AXFontName"] as? String ?? "."
        let scale = StyledRun.fontScale(superscript: attributes[.accessibilitySuperscript] as? Int ?? 0)
        self.init(
            text: text, name: name, size: (font?["AXFontSize"] as? Double).map { $0 / scale },
            isSystemFont: name.hasPrefix("."),
            styles: NotesCommand.paragraphStyle(attributes).map { [$0.style] } ?? [])
    }

    fileprivate init(_ text: String, rtfAttributes attributes: [NSAttributedString.Key: Any]) {
        let font = attributes[.font] as? NSFont, name = font?.fontName ?? "."
        let scale = StyledRun.fontScale(superscript: attributes[.superscript] as? Int ?? 0)
        // RTF has these for the system font.
        let systemFaces = ["HelveticaNeue", "HelveticaNeue-Bold", "HelveticaNeue-Italic", "HelveticaNeue-BoldItalic"]
        self.init(
            text: text, name: name, size: font.map { $0.pointSize / scale },
            isSystemFont: name.hasPrefix(".") || systemFaces.contains(name), styles: [.title, .heading, .body])
    }
}

extension StyledRun {
    /// Inline styles of text that Notes describes through Accessibility.
    init(_ text: String, attributes: [NSAttributedString.Key: Any], font: PickedFont) {
        self.init(text)
        superscript = attributes[.accessibilitySuperscript] as? Int ?? 0
        fontName = font.name
        fontSize = font.size
        italic = font.isItalic
        // Headings are set in a bold font without being "bold". Italics and a font picked by
        // hand replace the heading's own weight, so there bold has to be spelled out.
        let inHeading = NotesCommand.paragraphStyle(attributes)?.isHeading == true
        bold = font.isBold && !(inHeading && !italic && fontName == nil)
        underline = (attributes[.accessibilityUnderline] as? Int ?? 0) != 0
        strikethrough = attributes[.accessibilityStrikethrough] as? Bool ?? false
        link = attributes[.accessibilityLink] as? URL
        hasUnknownLink = link == nil && attributes[.accessibilityLink] != nil
        highlight = Highlight(styleName: attributes[.accessibilityStyleName] as? String ?? "")
        if attributes[.accessibilityLink] == nil {
            setTint((attributes[.accessibilityForegroundColor] as CFTypeRef?).flatMap(Self.color))
        }
    }

    /// For text in block quotes, which Notes only gives away as RTF. Fails if it has a
    /// highlight in an unknown color.
    init?(_ text: String, rtfAttributes attributes: [NSAttributedString.Key: Any], font: PickedFont) {
        self.init(text)
        superscript = attributes[.superscript] as? Int ?? 0
        fontName = font.name
        fontSize = font.size
        bold = font.isBold
        italic = font.isItalic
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
        if attributes[.link] == nil {
            setTint((attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)?.cgColor)
        }
    }

    /// Leaves out grays, since the color that text has by itself is one. The color of a
    /// highlight wins over one picked by hand.
    private mutating func setTint(_ color: CGColor?) {
        guard highlight == nil, let parts = color?.components, parts.count == 4 else { return }
        let picked = Tint(red: parts[0], green: parts[1], blue: parts[2])
        if !picked.isGray { tint = picked }
    }

    private static func color(_ value: CFTypeRef) -> CGColor? {
        CFGetTypeID(value) == CGColor.typeID ? (value as! CGColor) : nil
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
        return if let listPrefix = listPrefix(attributes) {
            lists.first { listPrefix.hasPrefix($0.name) }?.command ?? .numberedList
        } else {
            paragraphStyles.first { styleName.hasPrefix($0.name) }?.command
        }
    }

    /// What is in front of a list item, such as "checklist item, completed".
    fileprivate static func listPrefix(_ attributes: [NSAttributedString.Key: Any]) -> String? {
        let prefix = (attributes[.accessibilityListItemPrefix] as? NSAttributedString)?.string
            ?? attributes[.accessibilityListItemPrefix] as? String
        return prefix?.isEmpty == false ? prefix : nil
    }

    var isHeading: Bool { self == .title || self == .heading || self == .subheading }

    /// The same style as notes are stored with. Body stands for lists, whose text looks like it.
    var style: NoteBody.Paragraph.Style {
        switch self {
        case .title: .title
        case .heading: .heading
        case .subheading: .subheading
        case .monostyled: .monostyled
        default: .body
        }
    }

    private static let paragraphStyles: [(name: String, command: NotesCommand)] = [
        ("Title", .title), ("Heading", .heading), ("Subheading", .subheading), ("Body", .body),
        ("Fixed width", .monostyled),
    ]
    private static let lists: [(name: String, command: NotesCommand)] = [
        ("checklist", .checklist), ("dash", .dashedList), ("bullet", .bulletedList),
    ]
}
