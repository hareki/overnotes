import AppKit
import ApplicationServices
import OvernotesCore

/// The text area that shows a note.
package struct NoteEditor {
    private static let longestPrefix = 2000

    package let element: AXUIElement
    /// The identifier that Notes' links and database use for the note.
    package let noteIdentifier: String
    private var patience: Float?

    /// Fails when focus is somewhere else, such as the search field or a table.
    /// - Parameter patience: How many seconds to wait for each answer, if not as long as usual.
    package init?(focusedIn application: AXUIElement, patience: Float? = nil) {
        guard let focused: AXUIElement = application.value(kAXFocusedUIElementAttribute) else { return nil }
        if let patience { focused.limitWaiting(to: patience) }
        guard focused.role == kAXTextAreaRole else { return nil }
        self.init(focused)
        self.patience = patience
    }

    /// The editor in the front window, whether or not it has focus. Most of the time it has,
    /// which saves a search through the window.
    package init?(shownIn application: AXUIElement) {
        // Notes and folders are listed in these. They can be long, and hold no editor.
        let lists: Set = [kAXOutlineRole, kAXTableRole, kAXListRole]
        let editor = NoteEditor(focusedIn: application)
            ?? application.focusedWindow?.firstDescendant(depth: 6, notInside: lists) { element, role in
                role == kAXTextAreaRole ? NoteEditor(element) : nil
            }
        guard let editor else { return nil }
        self = editor
    }

    private init?(_ element: AXUIElement) {
        guard let identifier = Self.noteIdentifier(of: element) else { return nil }
        self.element = element
        noteIdentifier = identifier
    }

    /// The note that an editor or a cell in the list is for, from an identifier such as
    /// "ICMNoteListCell, Note[id=…]".
    package static func noteIdentifier(of element: AXUIElement) -> String? {
        guard let identifier: String = element.value(kAXIdentifierAttribute),
              let start = identifier.range(of: "Note[id=")?.upperBound
        else { return nil }
        return String(identifier[start...].prefix { $0 != "]" })
    }

    /// Puts the caret in a note that Notes is about to show. Returns whether it came to that.
    /// - Parameters:
    ///   - previous: The note that Notes showed before, or nil if it showed none.
    ///   - asksForPassword: Runs once Notes seems to ask for a password in place of showing the
    ///     note. The search goes on, as a locked note can also be unlocked already.
    @MainActor @discardableResult
    package static func focus(
        _ note: String, after previous: String? = nil, in application: AXUIElement,
        asksForPassword: (@MainActor () -> Void)? = nil
    ) async -> Bool {
        var asksForPassword = asksForPassword
        // Another locked note may be asking for its own.
        let previousField = asksForPassword == nil ? nil : application.focusedPasswordField
        for _ in 0..<50 where !Task.isCancelled {
            let editor = NoteEditor(shownIn: application)
            if let editor, editor.noteIdentifier == note {
                editor.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
                return true
            }
            if editor == nil, let ask = asksForPassword {
                let field = application.focusedPasswordField
                // Without a window, Notes may just be too busy to answer.
                let isPreviousGone = previous != nil && application.focusedWindow != nil
                if isPreviousGone || (field != nil && field != previousField) {
                    asksForPassword = nil
                    ask()
                }
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    package var selection: Range<Int>? { element.range(kAXSelectedTextRangeAttribute) }

    /// How much Notes enlarges the note, or nil if its beginning does not tell.
    package var zoom: Double? {
        guard let length else { return nil }
        let beginning: NSAttributedString? = element.value(
            kAXAttributedStringForRangeParameterizedAttribute, for: (0..<min(length, 1000)).axValue)
        return beginning?.notesZoom
    }

    /// Where the caret is, or nil while text is selected.
    package var caret: Int? { selection.flatMap { $0.isEmpty ? $0.lowerBound : nil } }

    /// How long the note is, in UTF-16 units.
    package var length: Int? { element.value(kAXNumberOfCharactersAttribute) }

    /// True while an input method is still composing the word at the caret.
    package var isComposing: Bool { !(element.range("AXTextInputMarkedRange")?.isEmpty ?? true) }

    /// The text between the start of the caret's paragraph and the caret, looking
    /// back no further than `longestPrefix`.
    package func paragraphPrefix(upTo caret: Int) -> String? {
        let start = max(0, caret - Self.longestPrefix)
        guard start < caret else { return "" }
        guard let text: String = element.value(kAXStringForRangeParameterizedAttribute, for: (start..<caret).axValue)
        else { return nil }
        guard let lineBreak = text.lastIndex(of: "\n") else { return text }
        return String(text[text.index(after: lineBreak)...])
    }

    /// The text with its styles, or nil if Notes does not tell. Links have their URL, where
    /// Notes only names the element that knows it. From the first one that does not answer on,
    /// they are unknown.
    package func styledText(in range: Range<Int>) -> StyledText? {
        if let described: NSAttributedString = element.value(
            kAXAttributedStringForRangeParameterizedAttribute, for: range.axValue), described.length > 0 {
            let text = NSMutableAttributedString(attributedString: described)
            let all = NSRange(location: 0, length: described.length)
            described.enumerateAttribute(.accessibilityLink, in: all) { link, range, stop in
                guard let link = link.flatMap(AXUIElement.cast) else { return }
                if let patience { link.limitWaiting(to: patience) }
                if let url: URL = link.value(kAXURLAttribute) {
                    text.addAttribute(.accessibilityLink, value: url, range: range)
                } else {
                    // The wait for every other link would come on top.
                    stop.pointee = true
                }
            }
            return StyledText(described: text)
        }
        // Accessibility does not describe block quotes.
        guard let data: Data = element.value(kAXRTFForRangeParameterizedAttribute, for: range.axValue),
              let text = NSAttributedString(rtf: data, documentAttributes: nil)
        else { return nil }
        return StyledText(quoted: text)
    }

    package func moveCaret(to position: Int) -> Bool { select(position..<position) }

    package func select(_ range: Range<Int>) -> Bool {
        element.set(kAXSelectedTextRangeAttribute, to: range.axValue)
    }

    /// Replaces text in a single edit, without selecting it. If the caret is in front of
    /// `range`, the new text gets the style that text typed there would have.
    package func replace(_ range: Range<Int>, with text: String) -> Bool {
        let edit: [String: CFTypeRef] = ["AXReplacementRange": range.axValue, "AXReplacementText": text as CFString]
        return element.value("AXReplaceRangeWithText", for: edit as CFDictionary) ?? false
    }

    /// Where `range` is on screen.
    package func bounds(of range: Range<Int>) -> NSRect? {
        element.value(kAXBoundsForRangeParameterizedAttribute, for: range.axValue, as: AXValue.self)?.rect
    }

    /// The middle of the text that `range` covers on its first line. `bounds(of:)`
    /// is no help there: it widens to the whole note once a range reaches a line end.
    package func firstLineMidX(of range: Range<Int>) -> CGFloat? {
        guard let line: Int = element.value(kAXLineForIndexParameterizedAttribute, for: range.lowerBound as CFNumber),
              let lineRange = element.value(kAXRangeForLineParameterizedAttribute, for: line as CFNumber, as: AXValue.self)?.range,
              let first = bounds(of: range.lowerBound..<range.lowerBound + 1)
        else { return nil }
        let end = min(range.upperBound, lineRange.upperBound)
        let last = end - 1 > range.lowerBound ? bounds(of: end - 1..<end) : nil
        return (first.minX + (last?.minX ?? first.minX)) / 2
    }

    /// The part of the screen that shows the note.
    package var visibleFrame: NSRect? { element.parent?.frame }
}
