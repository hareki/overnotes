import AppKit
import ApplicationServices
import OvernotesAccessibility
import OvernotesCore

/// The text area that shows a note.
struct NoteEditor {
    private static let longestPrefix = 2000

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
        // Notes and folders are listed in these. They can be long, and hold no editor.
        let lists: Set = [kAXOutlineRole, kAXTableRole, kAXListRole]
        let editor = application.focusedWindow?.firstDescendant(depth: 6, notInside: lists) { element, role in
            role == kAXTextAreaRole ? NoteEditor(element) : nil
        }
        guard let editor else { return nil }
        self = editor
    }

    private init?(_ element: AXUIElement) {
        guard element.role == kAXTextAreaRole, let identifier = Self.noteIdentifier(of: element) else { return nil }
        self.element = element
        noteIdentifier = identifier
    }

    /// The note that an editor or a cell in the list is for, from an identifier such as
    /// "ICMNoteListCell, Note[id=…]".
    static func noteIdentifier(of element: AXUIElement) -> String? {
        guard let identifier: String = element.value(kAXIdentifierAttribute),
              let start = identifier.range(of: "Note[id=")?.upperBound
        else { return nil }
        return String(identifier[start...].prefix { $0 != "]" })
    }

    /// Puts the caret in a note that Notes is about to show. Returns whether it came to that.
    @MainActor @discardableResult
    static func focus(_ note: String, in application: AXUIElement) async -> Bool {
        for _ in 0..<50 where !Task.isCancelled {
            if let editor = NoteEditor(shownIn: application), editor.noteIdentifier == note {
                editor.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
                return true
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    var selection: Range<Int>? { element.range(kAXSelectedTextRangeAttribute) }

    /// Where the caret is, or nil while text is selected.
    var caret: Int? { selection.flatMap { $0.isEmpty ? $0.lowerBound : nil } }

    /// How long the note is, in UTF-16 units.
    var length: Int? { element.value(kAXNumberOfCharactersAttribute) }

    /// True while an input method is still composing the word at the caret.
    var isComposing: Bool { !(element.range("AXTextInputMarkedRange")?.isEmpty ?? true) }

    /// The text between the start of the caret's paragraph and the caret, looking
    /// back no further than `longestPrefix`.
    func paragraphPrefix(upTo caret: Int) -> String? {
        let start = max(0, caret - Self.longestPrefix)
        guard start < caret else { return "" }
        guard let text: String = element.value(kAXStringForRangeParameterizedAttribute, for: (start..<caret).axValue)
        else { return nil }
        guard let lineBreak = text.lastIndex(of: "\n") else { return text }
        return String(text[text.index(after: lineBreak)...])
    }

    /// The text with its styles, or nil if Notes does not tell. Links have their URL, where
    /// Notes only names the element that knows it.
    func styledText(in range: Range<Int>) -> StyledText? {
        if let described: NSAttributedString = element.value(
            kAXAttributedStringForRangeParameterizedAttribute, for: range.axValue), described.length > 0 {
            let text = NSMutableAttributedString(attributedString: described)
            let all = NSRange(location: 0, length: described.length)
            described.enumerateAttribute(.accessibilityLink, in: all) { link, range, _ in
                guard let url = link.flatMap(AXUIElement.cast)?.value(kAXURLAttribute, as: URL.self) else { return }
                text.addAttribute(.accessibilityLink, value: url, range: range)
            }
            return StyledText(described: text)
        }
        // Accessibility does not describe block quotes.
        guard let data: Data = element.value(kAXRTFForRangeParameterizedAttribute, for: range.axValue),
              let text = NSAttributedString(rtf: data, documentAttributes: nil)
        else { return nil }
        return StyledText(quoted: text)
    }

    func moveCaret(to position: Int) -> Bool { select(position..<position) }

    func select(_ range: Range<Int>) -> Bool {
        element.set(kAXSelectedTextRangeAttribute, to: range.axValue)
    }

    /// Replaces text in a single edit, without selecting it. If the caret is in front of
    /// `range`, the new text gets the style that text typed there would have.
    func replace(_ range: Range<Int>, with text: String) -> Bool {
        let edit: [String: CFTypeRef] = ["AXReplacementRange": range.axValue, "AXReplacementText": text as CFString]
        return element.value("AXReplaceRangeWithText", for: edit as CFDictionary) ?? false
    }

    /// Where `range` is on screen.
    func bounds(of range: Range<Int>) -> NSRect? {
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

    /// The part of the screen that shows the note.
    var visibleFrame: NSRect? { element.value(kAXParentAttribute, as: AXUIElement.self)?.frame }
}
