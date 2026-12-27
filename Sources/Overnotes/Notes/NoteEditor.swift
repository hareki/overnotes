import AppKit
import ApplicationServices
import OvernotesCore

/// The text area that shows a note.
struct NoteEditor {
    private static let identifierPrefix = "Note[id="

    let element: AXUIElement
    /// The identifier that Notes' links and database use for the note.
    let noteIdentifier: String

    /// Fails when focus is somewhere else, such as the search field or a table.
    init?(focusedIn application: AXUIElement) {
        guard let focused: AXUIElement = application.value(kAXFocusedUIElementAttribute) else { return nil }
        self.init(focused)
    }

    /// The editor in the front window, whether or not it has focus.
    init?(shownIn application: AXUIElement) {
        func search(_ element: AXUIElement, depth: Int) -> NoteEditor? {
            let role = element.role
            if role == kAXTextAreaRole, let editor = NoteEditor(element) { return editor }
            // Notes and folders are listed in these. They can be long, and hold no editor.
            let lists = [kAXOutlineRole, kAXTableRole, kAXListRole]
            guard depth > 0, !lists.contains(role ?? "") else { return nil }
            for child in element.children {
                if let editor = search(child, depth: depth - 1) { return editor }
            }
            return nil
        }
        guard let window = application.focusedWindow, let editor = search(window, depth: 6) else { return nil }
        self = editor
    }

    private init?(_ element: AXUIElement) {
        guard element.role == kAXTextAreaRole,
              let identifier: String = element.value(kAXIdentifierAttribute),
              identifier.hasPrefix(Self.identifierPrefix)
        else { return nil }
        self.element = element
        noteIdentifier = String(identifier.dropFirst(Self.identifierPrefix.count).dropLast())
    }

    var selection: Range<Int>? { element.range(kAXSelectedTextRangeAttribute) }

    /// True while an input method is still composing the word at the caret.
    var isComposing: Bool { !(element.range("AXTextInputMarkedRange")?.isEmpty ?? true) }

    /// The text between the start of the caret's paragraph and the caret, looking
    /// back no further than `limit`.
    func paragraphPrefix(upTo caret: Int, limit: Int = 2000) -> String? {
        let start = max(0, caret - limit)
        guard start < caret else { return "" }
        guard let text: String = element.value(kAXStringForRangeParameterizedAttribute, for: (start..<caret).axValue)
        else { return nil }
        guard let lineBreak = text.lastIndex(of: "\n") else { return text }
        return String(text[text.index(after: lineBreak)...])
    }

    /// The text with its styles. Links have their URL, where Notes only names the
    /// element that knows it.
    func attributedText(in range: Range<Int>) -> NSAttributedString? {
        guard let described: NSAttributedString = element.value(
            kAXAttributedStringForRangeParameterizedAttribute, for: range.axValue)
        else { return nil }
        let text = NSMutableAttributedString(attributedString: described)
        let all = NSRange(location: 0, length: described.length)
        described.enumerateAttribute(.accessibilityLink, in: all) { link, range, _ in
            guard let url = link.flatMap(AXUIElement.cast)?.value(kAXURLAttribute, as: URL.self) else { return }
            text.addAttribute(.accessibilityLink, value: url, range: range)
        }
        return text
    }

    /// Whether all of `range` looks the same. Works in block quotes too, where
    /// `attributedText(in:)` does not.
    func isUniform(_ range: Range<Int>) -> Bool {
        guard let data: Data = element.value(kAXRTFForRangeParameterizedAttribute, for: range.axValue),
              let text = NSAttributedString(rtf: data, documentAttributes: nil), text.length > 0
        else { return false }
        let all = NSRange(location: 0, length: text.length)
        var uniform = NSRange()
        text.attributes(at: 0, longestEffectiveRange: &uniform, in: all)
        return uniform == all
    }

    /// Where `range` is on screen, with the origin at the top left of the main display.
    func bounds(of range: Range<Int>) -> CGRect? {
        element.value(kAXBoundsForRangeParameterizedAttribute, for: range.axValue, as: AXValue.self)?.rect
    }

    /// The middle of the text that `range` covers on its first line. `bounds(of:)`
    /// is no help there: it widens to the whole note once a range reaches a line end.
    func firstLineMidX(of range: Range<Int>) -> CGFloat? {
        guard let line: Int = element.value(kAXLineForIndexParameterizedAttribute, for: range.lowerBound as CFNumber),
              let lineRange = element.value(kAXRangeForLineParameterizedAttribute, for: line as CFNumber, as: AXValue.self)?.range,
              let first = bounds(of: range.lowerBound..<range.lowerBound + 1)
        else { return nil }
        let end = min(range.upperBound, lineRange.upperBound)
        let last = end - 1 > range.lowerBound ? bounds(of: end - 1..<end) : nil
        return (first.minX + (last?.minX ?? first.minX)) / 2
    }

    /// The part of the screen that shows the note, measured like `bounds(of:)`.
    var visibleFrame: CGRect? { element.value(kAXParentAttribute, as: AXUIElement.self)?.frame }
}
