import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OvernotesCore

/// Why a run cannot go on.
struct Interruption: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

/// A note of the test's own, open in Notes. All typing goes to Notes alone, and only for as
/// long as this note has the focus and nobody touches the keyboard or the mouse.
@MainActor
final class ScratchNote {
    private static let title = "Overnotes live test\n"
    /// Remembers the note, so that every run uses the same one.
    private static let record = URL.cachesDirectory.appending(path: "dev.hareki.overnotes.live-test")

    private let notes: NSRunningApplication
    private let application: AXUIElement
    private var editor: AXUIElement!
    private var identifier = ""
    private let previousNote: String?
    private let previousApp: NSRunningApplication?

    init() throws {
        guard AXIsProcessTrusted() else { throw Interruption("no access to Notes, which the installed Overnotes needs as well") }
        guard let notes = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").first
        else { throw Interruption("Notes is not running") }
        self.notes = notes
        application = AXUIElementCreateApplication(notes.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 2)

        let patience = ContinuousClock.now + .seconds(60)
        while Self.secondsSinceInput < 4 {
            guard .now < patience else { throw Interruption("the Mac is in use") }
            Self.wait(200)
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        previousNote = Self.shownNote(in: application).map(Self.identifier)
        notes.activate()
        Self.wait(600)
        try open()
        // Overnotes starts listening once Notes is active.
        Self.wait(500)
        try check()
    }

    private func open() throws {
        if let known = try? String(contentsOf: Self.record, encoding: .utf8), show(known) {
            identifier = known
        } else {
            menuItem("File", "New Note").map { _ = AXUIElementPerformAction($0, kAXPressAction as CFString) }
            Self.wait(1000)
            guard let created = Self.shownNote(in: application), Self.identifier(created) != previousNote,
                  created.value(kAXNumberOfCharactersAttribute) == 0
            else { throw Interruption("could not create a note") }
            identifier = Self.identifier(created)
            try identifier.write(to: Self.record, atomically: true, encoding: .utf8)
        }
        editor = Self.shownNote(in: application)
        editor.set(kAXFocusedAttribute, to: kCFBooleanTrue)
        Self.wait(200)
        guard length == 0 || text.hasPrefix(Self.title.dropLast(2)) else { throw Interruption("the scratch note holds something else") }
        select(0..<length)
        insert(Self.title)
    }

    /// Goes back to the note that was open before, but only once no key press is left on its
    /// way that could end up there.
    func close() throws {
        Self.wait(700)
        try check()
        select(length..<length)
        let before = length
        try type(".", every: 10)
        Self.wait(700)
        guard length == before + 1 else { throw Interruption("key presses are stuck, so Notes stays in the scratch note") }
        if let previousNote, previousNote != identifier { _ = show(previousNote) }
        if let previousApp, previousApp != notes { previousApp.activate() }
    }

    func check() throws {
        guard application.value(kAXFrontmostAttribute) == true else { throw Interruption("Notes is no longer in front") }
        let focused: AXUIElement? = application.value(kAXFocusedUIElementAttribute)
        guard focused.map(Self.identifier) == identifier else { throw Interruption("the scratch note lost the focus") }
        try checkForInput()
    }

    /// Nothing but the user moves the focus, and Notes need not answer for this.
    private func checkForInput() throws {
        guard Self.secondsSinceInput > 0.5 else { throw Interruption("the Mac is in use") }
    }

    /// Leaves Notes with the focus in the text or in the search field, and comes back to the text.
    func leaveAndReturn(fromSearchField: Bool) throws {
        try check()
        if fromSearchField {
            press(kVK_ANSI_F, [.maskCommand, .maskAlternate])
            Self.wait(300)
            let focused: AXUIElement? = application.value(kAXFocusedUIElementAttribute)
            guard focused?.role == kAXTextFieldRole else { throw Interruption("found no search field") }
        }
        let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        finder?.activate()
        Self.wait(500)
        notes.activate()
        Self.wait(800)
        editor.set(kAXFocusedAttribute, to: kCFBooleanTrue)
        Self.wait(300)
        try check()
    }

    // MARK: Editing

    /// Starts over with an empty paragraph. Returns where it starts.
    func startParagraph(_ style: String, tail: String = "") throws -> Int {
        try check()
        let start = Self.title.utf16.count
        select(start..<length)
        if length > start { press(kVK_Delete) }
        Self.wait(60)
        // Otherwise text typed here can take on the style of what was deleted.
        for position in [0, start] {
            select(position..<position)
            Self.wait(30)
        }
        for item in ["Body", style] {
            menuItem("Format", item).map { _ = AXUIElementPerformAction($0, kAXPressAction as CFString) }
            Self.wait(80)
        }
        if !tail.isEmpty {
            try type(tail, every: 8)
            Self.wait(150)
            select(start..<start)
            Self.wait(60)
        }
        guard caret == start, length <= start + tail.utf16.count + 1 else { throw Interruption("could not empty the scratch note") }
        return start
    }

    func select(_ range: Range<Int>) { editor.set(kAXSelectedTextRangeAttribute, to: range.axValue) }

    /// Puts text at the caret without typing it.
    func insert(_ text: String) { editor.set(kAXSelectedTextAttribute, to: text as CFString) }

    func type(_ text: String, every milliseconds: Int) throws {
        for character in text {
            try checkForInput()
            press(0, typing: String(character))
            Self.wait(milliseconds)
        }
    }

    func undo() { press(kVK_ANSI_Z, .maskCommand) }

    private func press(_ keyCode: Int, _ flags: CGEventFlags = [], typing text: String? = nil) {
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: CGKeyCode(keyCode), keyDown: isDown)
            event?.flags = flags
            if let units = text.map({ Array($0.utf16) }) {
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event?.postToPid(notes.processIdentifier)
        }
    }

    // MARK: Reading

    var text: String { editor.value(kAXValueAttribute) ?? "" }
    var length: Int { editor.value(kAXNumberOfCharactersAttribute) ?? 0 }
    var caret: Int? {
        let range = editor.value(kAXSelectedTextRangeAttribute, as: AXValue.self)?.range
        return range?.isEmpty == true ? range?.lowerBound : nil
    }

    /// The text from `start` on, written like the expected text of a `Case`.
    func describe(from start: Int) -> String {
        let range = start..<max(start, length)
        guard !range.isEmpty else { return "" }
        let text: NSAttributedString? = editor.value(kAXAttributedStringForRangeParameterizedAttribute, for: range.axValue)
        let style = NotesCommand.paragraphStyle(of: text)
        var parts: [(styles: String, text: String)] = []
        for run in text.map({ runs(of: $0, inHeading: style?.isHeading == true) }) ?? quotedRuns(in: range) {
            let flags = [("b", run.bold), ("i", run.italic), ("s", run.strikethrough), ("h", run.highlight != nil), ("l", run.link != nil)]
            let styles = flags.filter(\.1).map(\.0).joined()
            if parts.last?.styles == styles { parts[parts.count - 1].text += run.text } else { parts.append((styles, run.text)) }
        }
        let line = parts.map { $0.styles.isEmpty ? $0.text : "[\($0.styles)|\($0.text)]" }.joined()
        let isChecked = (text?.attribute(.accessibilityListItemPrefix, at: 0, effectiveRange: nil) as? NSAttributedString)?
            .string.hasSuffix(" completed") == true
        let name = style == .body ? "" : isChecked ? "checked: " : style.map { "\($0): " } ?? "?: "
        // Notes ends some paragraphs with a line break at the end of a note.
        return name + line.trimmingCharacters(in: .newlines)
    }

    private func runs(of text: NSAttributedString, inHeading: Bool) -> [StyledRun] {
        var runs: [StyledRun] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            var run = StyledRun(text.attributedSubstring(from: range).string, attributes: attributes, inHeading: inHeading)
            // Notes names an element that knows the address.
            if attributes[.accessibilityLink] != nil { run.link = run.link ?? URL(string: "link:") }
            runs.append(run)
        }
        return runs
    }

    /// Notes only gives away block quotes as RTF.
    private func quotedRuns(in range: Range<Int>) -> [StyledRun] {
        guard let data: Data = editor.value(kAXRTFForRangeParameterizedAttribute, for: range.axValue),
              let text = NSAttributedString(rtf: data, documentAttributes: nil)
        else { return [] }
        var runs: [StyledRun] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            var run = StyledRun(rtfAttributes: attributes) ?? StyledRun("")
            run.text = text.attributedSubstring(from: range).string
            runs.append(run)
        }
        return runs
    }

    // MARK: Finding things in Notes

    private func show(_ note: String) -> Bool {
        guard let url = URL(string: "applenotes://showNote?identifier=\(note)") else { return false }
        NSWorkspace.shared.open(url)
        Self.wait(800)
        return Self.shownNote(in: application).map(Self.identifier) == note
    }

    private func menuItem(_ path: String...) -> AXUIElement? {
        path.reduce(application.value(kAXMenuBarAttribute)) { parent, title in
            let children = parent?.children ?? []
            return (children.first?.role == kAXMenuRole ? children[0].children : children)
                .first { $0.value(kAXTitleAttribute) == title }
        }
    }

    private static func shownNote(in application: AXUIElement) -> AXUIElement? {
        func search(_ element: AXUIElement, depth: Int) -> AXUIElement? {
            if element.role == kAXTextAreaRole, !identifier(element).isEmpty { return element }
            guard depth > 0, ![kAXOutlineRole, kAXTableRole, kAXListRole].contains(element.role) else { return nil }
            return element.children.lazy.compactMap { search($0, depth: depth - 1) }.first
        }
        return application.value(kAXFocusedWindowAttribute).flatMap { search($0, depth: 6) }
    }

    private static func identifier(_ editor: AXUIElement) -> String {
        let identifier: String = editor.value(kAXIdentifierAttribute) ?? ""
        return identifier.hasPrefix("Note[id=") ? String(identifier.dropFirst(8).dropLast()) : ""
    }

    private static var secondsSinceInput: Double {
        [CGEventType.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
    }

    static func wait(_ milliseconds: Int) { usleep(UInt32(milliseconds) * 1000) }
}

extension AXUIElement {
    fileprivate func value<Value>(_ attribute: String, as type: Value.Type = Value.self) -> Value? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, attribute as CFString, &value) == .success ? value as? Value : nil
    }

    fileprivate func value<Value>(_ attribute: String, for parameter: CFTypeRef) -> Value? {
        var value: CFTypeRef?
        let result = AXUIElementCopyParameterizedAttributeValue(self, attribute as CFString, parameter, &value)
        return result == .success ? value as? Value : nil
    }

    fileprivate func set(_ attribute: String, to value: CFTypeRef) {
        AXUIElementSetAttributeValue(self, attribute as CFString, value)
    }

    fileprivate var children: [AXUIElement] { value(kAXChildrenAttribute) ?? [] }
    fileprivate var role: String? { value(kAXRoleAttribute) }
}

extension AXValue {
    fileprivate var range: Range<Int>? {
        var range = CFRange()
        return AXValueGetValue(self, .cfRange, &range) ? range.location..<range.location + range.length : nil
    }
}

extension Range<Int> {
    fileprivate var axValue: AXValue {
        var range = CFRange(location: lowerBound, length: count)
        return AXValueCreate(.cfRange, &range)!
    }
}
