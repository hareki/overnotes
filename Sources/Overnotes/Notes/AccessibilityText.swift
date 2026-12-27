import AppKit
import ApplicationServices
import OvernotesCore

/// Inline styles of text that Notes describes through Accessibility.
extension StyledRun {
    /// Splits `text` into runs. `reference` holds the attributes of plain text in
    /// the same paragraph: a Title is set in a bold font without being "bold".
    static func runs(in text: NSAttributedString, comparedTo reference: [NSAttributedString.Key: Any]) -> [StyledRun] {
        var runs: [StyledRun] = []
        let plain = FontTraits(reference)
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            var run = StyledRun(text.attributedSubstring(from: range).string)
            let traits = FontTraits(attributes)
            run.bold = traits.bold && !plain.bold
            run.italic = traits.italic
            run.apply(attributes)
            runs.append(run)
        }
        return runs
    }

    init(surrounding attributes: [NSAttributedString.Key: Any], inHeading: Bool) {
        self.init("")
        let traits = FontTraits(attributes)
        bold = traits.bold && !inHeading
        italic = traits.italic
        apply(attributes)
    }

    private mutating func apply(_ attributes: [NSAttributedString.Key: Any]) {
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
    static let accessibilityAttachment = NSAttributedString.Key("AXAttachment")
    /// The paragraph style's name, then ", <Color> highlight" if highlighted.
    static let accessibilityStyleName = NSAttributedString.Key("AXStyleName")
    static let accessibilityListPrefix = NSAttributedString.Key("AXListItemPrefix")
}

struct FontTraits: Equatable {
    var bold = false
    var italic = false

    init(_ attributes: [NSAttributedString.Key: Any]) {
        let font = attributes[.accessibilityFontKey] as? [String: Any]
        let name = font?["AXFontName"] as? String ?? ""
        bold = name.contains("Bold") || name.contains("Emphasized")
        italic = name.contains("Italic") || name.contains("Oblique")
    }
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

    init(_ attributes: [NSAttributedString.Key: Any]) {
        styleName = attributes[.accessibilityStyleName] as? String ?? ""
        listPrefix = (attributes[.accessibilityListPrefix] as? NSAttributedString)?.string
            ?? attributes[.accessibilityListPrefix] as? String ?? ""
    }

    var isHeading: Bool {
        ["Title", "Heading", "Subheading"].contains { styleName.hasPrefix($0) }
    }
    var isMonostyled: Bool { styleName.hasPrefix("Fixed width") }
    var isChecklist: Bool { listPrefix.hasPrefix("checklist") }
}
