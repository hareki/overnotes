import AppKit
import ApplicationServices
import OvernotesCore

/// The text area of the note that has keyboard focus.
struct NoteEditor {
    let element: AXUIElement

    /// Fails when focus is somewhere else, such as the search field or a table.
    init?(focusedIn application: AXUIElement) {
        guard let focused: AXUIElement = application.value(kAXFocusedUIElementAttribute) else { return nil }
        self.init(focused)
    }

    init?(_ element: AXUIElement) {
        guard element.role == kAXTextAreaRole,
              let identifier: String = element.value(kAXIdentifierAttribute),
              identifier.hasPrefix("Note[id=")
        else { return nil }
        self.element = element
    }

    var selection: Range<Int>? { element.range(kAXSelectedTextRangeAttribute) }
    var length: Int? { element.value(kAXNumberOfCharactersAttribute) }

    /// True while an input method is still composing the word at the caret.
    var isComposing: Bool { !(element.range("AXTextInputMarkedRange")?.isEmpty ?? true) }

    /// The text between the start of the caret's paragraph and the caret, looking
    /// back no further than `limit`.
    func paragraphPrefix(upTo caret: Int, limit: Int = 2000) -> String? {
        let start = max(0, caret - limit)
        guard start < caret else { return "" }
        guard let text: String = element.value(kAXStringForRangeParameterizedAttribute, for: (start..<caret).axValue)
        else { return nil }
        guard let lineBreak = text.lastIndex(where: \.isNewline) else { return text }
        return String(text[text.index(after: lineBreak)...])
    }

    func attributedText(in range: Range<Int>) -> NSAttributedString? {
        element.value(kAXAttributedStringForRangeParameterizedAttribute, for: range.axValue)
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
    var visibleFrame: CGRect? {
        element.value(kAXParentAttribute, as: AXUIElement.self)?.value("AXFrame", as: AXValue.self)?.rect
    }
}
