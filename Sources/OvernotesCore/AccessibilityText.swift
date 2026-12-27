import AppKit

/// Inline styles of text that Notes describes through Accessibility.
extension StyledRun {
    /// - Parameter inHeading: headings are set in a bold font without being "bold".
    static func runs(in text: NSAttributedString, inHeading: Bool) -> [StyledRun] {
        var runs: [StyledRun] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let string = text.attributedSubstring(from: range).string
            runs.append(StyledRun(string, attributes: attributes, inHeading: inHeading))
        }
        return runs
    }

    init(_ text: String, attributes: [NSAttributedString.Key: Any], inHeading: Bool) {
        self.init(text)
        let font = (attributes[.accessibilityFont] as? [String: Any])?["AXFontName"] as? String ?? ""
        italic = font.contains("Italic") || font.contains("Oblique")
        // Italics replace the heading's own weight, so there bold has to be spelled out.
        bold = (font.contains("Bold") || font.contains("Emphasized")) && (!inHeading || italic)
        underline = (attributes[.accessibilityUnderline] as? Int ?? 0) != 0
        strikethrough = attributes[.accessibilityStrikethrough] as? Bool ?? false
        link = attributes[.accessibilityLink] as? URL
        highlight = Highlight(styleName: attributes[.accessibilityStyleName] as? String ?? "")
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

/// What Accessibility tells about the paragraph that a text starts in.
struct ParagraphDescription {
    let style: NotesCommand?
    let alignment: NotesCommand

    /// - Parameter text: nil for a block quote, the only text Notes fails to describe.
    init(of text: NSAttributedString?) {
        guard let text, text.length > 0 else {
            style = .blockQuote
            alignment = .alignLeft
            return
        }
        let attributes = text.attributes(at: 0, effectiveRange: nil)
        let styleName = attributes[.accessibilityStyleName] as? String ?? ""
        let listPrefix = (attributes[.accessibilityListItemPrefix] as? NSAttributedString)?.string
            ?? attributes[.accessibilityListItemPrefix] as? String ?? ""
        style = if listPrefix.isEmpty {
            Self.styles.first { styleName.hasPrefix($0.name) }?.command
        } else {
            Self.lists.first { listPrefix.hasPrefix($0.name) }?.command ?? .numberedList
        }
        // Not the values of `NSTextAlignment`, which has center and right swapped.
        alignment = switch attributes[.accessibilityAlignment] as? Int {
        case 1: .alignRight
        case 2: .alignCenter
        case 3: .justify
        default: .alignLeft
        }
    }

    var isHeading: Bool { style == .title || style == .heading || style == .subheading }

    private static let styles: [(name: String, command: NotesCommand)] = [
        ("Title", .title), ("Heading", .heading), ("Subheading", .subheading), ("Body", .body),
        ("Fixed width", .monostyled),
    ]
    private static let lists: [(name: String, command: NotesCommand)] = [
        ("checklist", .checklist), ("dash", .dashedList), ("bullet", .bulletedList),
    ]
}
