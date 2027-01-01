import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OvernotesAccessibility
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
    private var editor: NoteEditor!
    private let previousNote: String?
    private let previousApp: NSRunningApplication?

    init() async throws {
        guard AXIsProcessTrusted() else { throw Interruption("no access to Notes, which the installed Overnotes needs as well") }
        guard let notes = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").first
        else { throw Interruption("Notes is not running") }
        self.notes = notes
        application = AXUIElementCreateApplication(notes.processIdentifier)
        application.limitWaiting(to: 2)

        let patience = ContinuousClock.now + .seconds(60)
        while Self.secondsSinceInput < 4 {
            guard .now < patience else { throw Interruption("the Mac is in use") }
            Self.wait(200)
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        previousNote = NoteEditor(shownIn: application)?.noteIdentifier
        notes.activate()
        Self.wait(600)
        try await open()
        // Overnotes starts listening once Notes is active.
        Self.wait(500)
        try check()
    }

    private func open() async throws {
        // One that was deleted or holds something else by now stays as it is.
        if let known = try? String(contentsOf: Self.record, encoding: .utf8), try await Self.isInFolder(known),
           let shown = show(known), Self.isUsable(shown) {
            editor = shown
        } else {
            editor = try create()
        }
        editor.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
        Self.wait(200)
        select(0..<length)
        insert(Self.title)
    }

    /// Notes still shows a note from Recently Deleted, but asks to recover it on every edit.
    private static func isInFolder(_ note: String) async throws -> Bool {
        try await NoteStore().changedLibrary()?.notes.contains { $0.identifier == note } == true
    }

    private static func isUsable(_ editor: NoteEditor) -> Bool {
        let text: String? = editor.element.value(kAXValueAttribute)
        return editor.length == 0 || text?.hasPrefix(title.dropLast(2)) == true
    }

    private func create() throws -> NoteEditor {
        let shown = NoteEditor(shownIn: application)?.noteIdentifier
        _ = application.menuItem(at: ["File", "New Note"])?.press()
        Self.wait(1000)
        guard let created = NoteEditor(shownIn: application), created.noteIdentifier != shown, created.length == 0
        else { throw Interruption("could not create a note") }
        try created.noteIdentifier.write(to: Self.record, atomically: true, encoding: .utf8)
        return created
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
        if let previousNote, previousNote != editor.noteIdentifier { _ = show(previousNote) }
        if let previousApp, previousApp != notes { previousApp.activate() }
    }

    func check() throws {
        guard application.value(kAXFrontmostAttribute) == true else { throw Interruption("Notes is no longer in front") }
        guard NoteEditor(focusedIn: application)?.noteIdentifier == editor.noteIdentifier
        else { throw Interruption("the scratch note lost the focus to \(focusDescription)") }
        try checkForInput()
    }

    /// What has the focus, without anything that the user wrote.
    private var focusDescription: String {
        guard let focused: AXUIElement = application.value(kAXFocusedUIElementAttribute) else { return "nothing" }
        let other = NoteEditor(focusedIn: application) == nil ? "" : " of another note"
        return (focused.role ?? "something that does not answer") + other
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
        editor.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
        Self.wait(300)
        try check()
    }

    // MARK: Editing

    /// Starts over with an empty paragraph. Returns where it starts.
    func startParagraph(_ style: NotesCommand, tail: String = "") throws -> Int {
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
        for command in [.body, style] {
            perform(command)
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

    func perform(_ command: NotesCommand) { _ = application.menuItem(at: command.menuPath)?.press() }

    func select(_ range: Range<Int>) { _ = editor.select(range) }

    /// Puts text at the caret without typing it.
    func insert(_ text: String) { editor.element.set(kAXSelectedTextAttribute, to: text as CFString) }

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

    var text: String { editor.element.value(kAXValueAttribute) ?? "" }
    var length: Int { editor.length ?? 0 }
    var caret: Int? { editor.caret }

    /// The text from `start` on, written like the expected text of a `Case`.
    func describe(from start: Int) -> String {
        let range = start..<max(start, length)
        guard !range.isEmpty else { return "" }
        let text = editor.styledText(in: range)
        let style = text?.isQuoted == true ? .blockQuote : text?.paragraph
        var parts: [(styles: String, text: String)] = []
        for run in text?.runs ?? [] {
            let flags = [("b", run.bold), ("i", run.italic), ("s", run.strikethrough), ("h", run.highlight != nil), ("l", run.link != nil)]
            let styles = flags.filter(\.1).map(\.0).joined()
            if parts.last?.styles == styles { parts[parts.count - 1].text += run.text } else { parts.append((styles, run.text)) }
        }
        let line = parts.map { $0.styles.isEmpty ? $0.text : "[\($0.styles)|\($0.text)]" }.joined()
        let name = style == .body ? "" : text?.isChecked == true ? "checked: " : style.map { "\($0): " } ?? "?: "
        // Notes ends some paragraphs with a line break at the end of a note.
        return name + line.trimmingCharacters(in: .newlines)
    }

    /// Where the window of the installed Overnotes' toolbar is, or nil while there is none.
    var toolbarFrame: CGRect? {
        // The live test goes by the same identifier.
        let overnotes = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)
            .map(\.processIdentifier).filter { $0 != getpid() }
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
        let toolbar = windows.first {
            overnotes.contains($0[kCGWindowOwnerPID] as? pid_t ?? 0)
                && $0[kCGWindowLayer] as? Int == NSWindow.Level.floating.rawValue
        }
        return (toolbar?[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    // MARK: Finding things in Notes

    /// Returns the note's editor, or nil if Notes does not show the note.
    private func show(_ note: String) -> NoteEditor? {
        NSWorkspace.shared.open(NoteDestination.url(ofNote: note))
        Self.wait(800)
        return NoteEditor(shownIn: application).flatMap { $0.noteIdentifier == note ? $0 : nil }
    }

    private static var secondsSinceInput: Double {
        [CGEventType.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min()!
    }

    static func wait(_ milliseconds: Int) { usleep(UInt32(milliseconds) * 1000) }
}
