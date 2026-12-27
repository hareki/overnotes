import AppKit
import ApplicationServices
import OvernotesCore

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
        let font = (attributes[.accessibilityFontKey] as? [String: Any])?["AXFontName"] as? String ?? ""
        italic = font.contains("Italic") || font.contains("Oblique")
        // Italics replace the heading's own weight, so there bold has to be spelled out.
        bold = (font.contains("Bold") || font.contains("Emphasized")) && (!inHeading || italic)
        underline = (attributes[.accessibilityUnderline] as? Int ?? 0) != 0
        strikethrough = attributes[.accessibilityStrikethrough] as? Bool ?? false
        if let link = attributes[.accessibilityLink] {
            self.link = AXUIElement.cast(link)?.value(kAXURLAttribute, as: URL.self)
        }
        highlight = Highlight(styleName: attributes[.accessibilityStyleName] as? String ?? "")
    }
}

extension AXUIElement {
    fileprivate static func cast(_ value: Any) -> AXUIElement? {
        let object = value as CFTypeRef
        guard CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        return (object as! AXUIElement)
    }
}

extension NSAttributedString.Key {
    static let accessibilityFontKey = NSAttributedString.Key("AXFont")
    static let accessibilityUnderline = NSAttributedString.Key("AXUnderline")
    static let accessibilityStrikethrough = NSAttributedString.Key("AXStrikethrough")
    static let accessibilityLink = NSAttributedString.Key("AXLink")
    /// The paragraph style's name, then ", <Color> highlight" if highlighted.
    static let accessibilityStyleName = NSAttributedString.Key("AXStyleName")
    static let accessibilityAlignment = NSAttributedString.Key("AXATextAlignmentValue")
    static let accessibilityListPrefix = NSAttributedString.Key("AXListItemPrefix")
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

/// What Accessibility tells about the paragraph a character belongs to.
struct ParagraphDescription {
    let styleName: String
    let listPrefix: String
    let alignment: NotesCommand

    init(_ attributes: [NSAttributedString.Key: Any]) {
        styleName = attributes[.accessibilityStyleName] as? String ?? ""
        listPrefix = (attributes[.accessibilityListPrefix] as? NSAttributedString)?.string
            ?? attributes[.accessibilityListPrefix] as? String ?? ""
        // Not the values of `NSTextAlignment`, which has center and right swapped.
        alignment = switch attributes[.accessibilityAlignment] as? Int {
        case 1: .alignRight
        case 2: .alignCenter
        case 3: .justify
        default: .alignLeft
        }
    }

    var isHeading: Bool {
        ["Title", "Heading", "Subheading"].contains { styleName.hasPrefix($0) }
    }
    var isMonostyled: Bool { styleName.hasPrefix("Fixed width") }
    var isChecklist: Bool { listPrefix.hasPrefix("checklist") }
}
