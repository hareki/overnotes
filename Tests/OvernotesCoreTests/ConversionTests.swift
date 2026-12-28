import Foundation
import Testing
@testable import OvernotesCore

/// A model of the note that knows text and highlights, for replaying a plan.
private struct Replay {
    private struct Cell {
        var character: Character
        var isHighlighted = false
    }

    /// Text on both sides, which the edit must leave alone.
    private static let before = "« ", after = " »"

    private var cells: [Cell]
    private var caret: Int
    private var selected = 0
    /// The text when a command arrived, which Notes shows, with any selection in brackets.
    private(set) var shown: [String] = []
    /// The changes still to come when the caret and the length say that the edit is done,
    /// or nil if they never do.
    private(set) var leftWhenDone: [Keystroke]?

    /// - Parameter source: ends with the typed character.
    init(_ plan: KeyPlan, typing source: String) {
        cells = (Self.before + source.dropLast() + Self.after).map { Cell(character: $0) }
        caret = cells.count - Self.after.count
        let end = Self.length(of: cells[..<caret]) + plan.caretOffset
        let maximum = Self.length(of: cells[...]) + plan.maximumGrowth
        var isDone: Bool {
            selected == 0 && Self.length(of: cells[..<caret]) == end && Self.length(of: cells[...]) <= maximum
        }
        for keystroke in plan.keystrokes {
            if keystroke.changesText { leftWhenDone?.append(keystroke) }
            press(keystroke, typed: source.last!, paste: plan.paste)
            if isDone, leftWhenDone == nil { leftWhenDone = [] }
        }
    }

    /// What became of the source, or nil if the text around it changed.
    var line: String? { Self.line(in: String(cells.map(\.character))) }

    private static func line(in text: String) -> String? {
        guard text.hasPrefix(Self.before), text.hasSuffix(Self.after) else { return nil }
        return String(text.dropFirst(Self.before.count).dropLast(Self.after.count))
    }
    var highlighted: String { String(cells.filter(\.isHighlighted).map(\.character)) }

    private static func length(of cells: ArraySlice<Cell>) -> Int { String(cells.map(\.character)).utf16.count }

    private mutating func press(_ keystroke: Keystroke, typed: Character, paste: KeyPlan.Paste?) {
        switch keystroke {
        case .typed: insert(String(typed))
        case .deleteBackward: move(by: -1); cells.remove(at: caret)
        case .deleteForward: cells.remove(at: caret)
        case .moveLeft: move(by: -1)
        // With a selection, the caret goes to its end.
        case .moveRight: move(by: selected > 0 ? selected : 1)
        case .selectBackward:
            caret -= 1
            selected += 1
        case .command(let command):
            let text = cells.map { String($0.character) }
            let selection = selected == 0 ? [] : ["["] + text[caret..<caret + selected] + ["]"]
            shown.append(Self.line(in: (text[..<caret] + selection + text[(caret + selected)...]).joined()) ?? "?")
            if command == .paste { insert(paste!.runs.map(\.text).joined()) }
            if command == .highlight { for index in caret..<caret + selected { cells[index].isHighlighted.toggle() } }
        }
    }

    private mutating func move(by distance: Int) {
        caret += distance
        selected = 0
    }

    private mutating func insert(_ text: String) {
        cells.replaceSubrange(caret..<caret + selected, with: text.map { Cell(character: $0) })
        caret += text.count
        selected = 0
    }
}

extension Keystroke {
    fileprivate var changesText: Bool {
        switch self {
        case .typed, .deleteBackward, .deleteForward, .command(.paste), .command(.highlight): true
        case .moveLeft, .moveRight, .selectBackward, .command: false
        }
    }
}

/// - Parameter content: The runs between the markers, or nil if they are plain text.
private func convert(
    _ source: String, inHeading: Bool = false, content: [StyledRun]? = nil,
    caretMatchesContent: Bool = true, endsAsItBegins: Bool = true
) -> Conversion? {
    let prefix = String(source.dropLast())
    guard case .inline(let style, let range, let contentRange) = MarkdownTrigger.completed(by: source.last!, after: prefix)
    else { return nil }
    return Conversion(
        style, over: range, in: prefix, inHeading: inHeading,
        content: content ?? [StyledRun(prefix.substring(utf16: contentRange))],
        caretMatchesContent: caretMatchesContent, endsAsItBegins: endsAsItBegins)
}

extension Conversion {
    fileprivate var swap: Swap? { if case .swap(let swap) = self { swap } else { nil } }
    fileprivate var plan: KeyPlan? { if case .keys(let plan) = self { plan } else { nil } }
}

@Suite struct Conversions {
    @Test(arguments: [
        ("say **bold**", "bold", NotesCommand.bold), ("👩‍👩‍👧 *đậm*", "đậm", .italic), ("a `mark`", "mark", .highlight),
        // Notes counts these in its own way, which only matters for key presses.
        ("**ทำ**", "ทำ", .bold),
    ])
    func swapsTextInASingleStyle(source: String, content: String, command: NotesCommand) throws {
        let swap = try #require(convert(source)?.swap)
        let prefix = String(source.dropLast())
        #expect(swap.content == content)
        #expect(swap.command == command)
        #expect(swap.source.upperBound == prefix.utf16.count)
        #expect(MarkdownTrigger.completed(by: source.last!, after: prefix.substring(utf16: swap.source)) != nil)
    }

    @Test func swapsWithoutACommandWhereTheStyleIsThereAlready() {
        var marked = StyledRun("b"), struck = StyledRun("b")
        marked.highlight = .blue
        struck.strikethrough = true
        #expect(convert("a `b`", content: [marked])?.swap?.command == .some(nil))
        #expect(convert("a ~~b~~", content: [struck])?.swap?.command == .some(nil))
        #expect(convert("**b**", inHeading: true)?.swap?.command == .some(nil))
        #expect(convert("*b*", inHeading: true)?.swap?.command == .italic)
    }

    @Test(arguments: [("a ~~b c~~", "a b c"), ("see [docs](a.dev)", "see docs"), ("~~👍🏽 gone~~", "👍🏽 gone")])
    func pastesWhatHasNoShortcut(source: String, expected: String) throws {
        let replay = Replay(try #require(convert(source)?.plan), typing: source)
        #expect(replay.line == expected)
        // The closing marker's last character never shows, and neither does a selection.
        #expect(replay.shown == [String(source.dropLast())])
        #expect(replay.leftWhenDone == [])
    }

    @Test func pastesTextInSeveralStyles() throws {
        let content = [StyledRun("a "), StyledRun("b").adding(.italic)]
        let plan = try #require(convert("**a b**", content: content, caretMatchesContent: false)?.plan)
        #expect(plan.paste?.runs == content.map { $0.adding(.bold) })
        #expect(Replay(plan, typing: "**a b**").shown == ["**a b*"])
    }

    @Test func pastedItalicsKeepAHeadingBold() {
        let run = convert("*b*", inHeading: true, caretMatchesContent: false)?.plan?.paste?.runs.first
        #expect(run?.italic == true)
        #expect(run?.bold == true)
    }

    @Test func highlightKeepsOtherStyles() throws {
        let content = [StyledRun("b "), StyledRun("c").adding(.bold)]
        let plan = try #require(convert("a `b c`", content: content, caretMatchesContent: false)?.plan)
        let replay = Replay(plan, typing: "a `b c`")
        #expect(plan.paste?.runs == content)
        #expect(replay.line == "a b c")
        #expect(replay.highlighted == "b c")
        #expect(replay.leftWhenDone == [])
    }

    @Test func highlightsTextThatIsOnlyPartlyHighlighted() {
        var marked = StyledRun("a")
        marked.highlight = .blue
        let plan = convert("`ab`", content: [marked, StyledRun("b")], caretMatchesContent: false)?.plan
        #expect(plan?.keystrokes.contains(.command(.highlight)) == true)
    }

    /// Text typed next takes on the style of what is deleted last.
    @Test(arguments: [true, false])
    func endsWithACharacterInTheSurroundingStyle(endsAsItBegins: Bool) throws {
        let content = [StyledRun("a "), StyledRun("b").adding(.bold)]
        let plan = try #require(
            convert("*a b*", content: content, caretMatchesContent: false, endsAsItBegins: endsAsItBegins)?.plan)
        #expect(plan.keystrokes.contains(.typed) == !endsAsItBegins)
        #expect(plan.keystrokes.last == .deleteForward)
        #expect(Replay(plan, typing: "*a b*").line == "a b")
        #expect(Replay(plan, typing: "*a b*").leftWhenDone == [])
    }

    /// Notes takes a different number of key presses for these than they have characters.
    @Test(arguments: ["*ทำ*", "~~हिन्दी~~", "[မြန်မာ](a.dev)", "~~မာ~~", "`မာ`"])
    func leavesTextAloneThatItCannotCount(source: String) {
        #expect(convert(source) == nil)
    }

    @Test func linkKeepsItsAddress() {
        #expect(convert("[docs](a.dev)")?.plan?.paste?.runs.first?.link == URL(string: "https://a.dev"))
    }
}

@Suite struct LineMarkers {
    private func plan(_ source: String) -> KeyPlan? {
        let prefix = String(source.dropLast())
        let text = NSAttributedString(string: prefix, attributes: [.accessibilityStyleName: "Body"])
        return MarkdownTrigger.completed(by: source.last!, after: prefix)
            .flatMap { Conversion($0, after: prefix, describedAs: text) { _ in nil } }?.plan
    }

    @Test(arguments: [
        ("# ", [NotesCommand.title]), ("## ", [.heading]), ("### ", [.subheading]), ("``` ", [.monostyled]),
        ("[] ", [.checklist]), ("> ", [.blockQuote, .body]), ("[x] ", [.paste]),
    ])
    func goAwayAndRunTheirCommands(source: String, expected: [NotesCommand]) throws {
        let plan = try #require(plan(source))
        let replay = Replay(plan, typing: source)
        #expect(replay.line == "")
        #expect(plan.keystrokes.compactMap { if case .command(let command) = $0 { command } else { nil } } == expected)
        // A checked item may come with a line break, so its last delete goes unnoticed.
        #expect(replay.leftWhenDone == (source == "[x] " ? [.deleteForward] : []))
        // Undo then brings back exactly what was typed.
        #expect(plan.keystrokes.first == .typed)
    }

    @Test func checkedItemIsPastedChecked() {
        #expect(plan("[x] ")?.paste?.isCheckedItem == true)
    }
}

@Suite struct RichText {
    @Test func encodesTextAndRuns() {
        let data = NotesRichText.encode([StyledRun("a"), StyledRun("b").adding(.bold)])
        #expect(Array(data) == [0x12, 2, 0x61, 0x62, 0x2a, 2, 0x08, 1, 0x2a, 4, 0x08, 1, 0x28, 1])
    }

    /// `NoteBody` is held to data that Notes encoded, so it can vouch for ours.
    @Test func readsBackAsWritten() throws {
        var bold = StyledRun("đậm "), struck = StyledRun("👍🏽"), marked = StyledRun("x"), link = StyledRun("docs")
        bold.bold = true
        bold.underline = true
        struck.italic = true
        struck.strikethrough = true
        marked.highlight = .mint
        link.link = URL(string: "https://a.dev/x")
        let runs = [bold, struck, marked, link]

        let paragraphs = try NoteBody(compressed: Run.document(NotesRichText.encode(runs, isCheckedItem: true))).paragraphs

        #expect(paragraphs.count == 1)
        #expect(paragraphs.first?.style == .checklist)
        #expect(paragraphs.first?.isChecked == true)
        #expect(paragraphs.first?.spans.map(\.run) == runs)
    }
}
